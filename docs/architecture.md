# Architecture

## Design choices

| Choice | Why |
|---|---|
| **Everything in BigQuery** | The survey export, the AI calls and the reports live in one place: no extra servers, no data copied out to call a model. |
| **One dataset, layered by prefix** (`bronze_`, `silver_`, `ref_`, `gold_`) | Simple permissions and one place to look; the prefix still shows the layer. |
| **Mask on load** | Customers type phone numbers and e-mails into free text. They are replaced before anything is stored or sent to a model. |
| **Stored procedures, one master call** | Files arrive irregularly, so runs are manual: one `CALL` does everything and reports a summary. A scheduler can call the same procedure later. |
| **Rebuild silver and gold each run** | Bronze keeps every row ever loaded, so a rebuild is always correct (late edits, re-sent files) and takes seconds. Only the AI step is incremental. |
| **Pay for each comment once** | Enrichment is keyed on `feedback_id` + `text_hash`: a comment is sent to Gemini again only if its text changes. Failed calls are not stored, so a rerun retries only those. |
| **No period tables** | Reports filter `completed_date` and group by day, week or month as needed. |

## Data flow

```
Cloud Storage (incoming/*.csv)
   │  sp_load_file(file_uri)
   ▼
bronze_feedback_staging   raw CSV text, seconds only, truncated after each load
bronze_feedback_raw       every row ever loaded, open text masked, partitioned by load date
bronze_file_metadata      one row per file: stops a file being loaded twice
   │  sp_build_silver()
   ▼
silver_feedback_clean     one row per Record ID (latest Last Modified), typed,
                          Source URL split into platform / OS / app version / customer type /
                          segment / journey code / screen, language detected, text hash
   │  sp_enrich()                                   ref_pain_point_taxonomy (versioned)
   ▼                                                      │ list in the prompt
silver_feedback_enriched  Gemini: English text, sentiment, intent, summary,
                          pain point IDs, "new pain point" suggestion
   │  sp_assign_pain_points()                             │ embeddings
   ▼                                                      ▼
silver_feedback_pain_points  comment × pain point: Gemini IDs, repaired IDs,
                             nearest match by VECTOR_SEARCH (< 0.25 cosine)
   │  sp_build_gold()
   ▼
gold_feedback_detail        one row per response: CES band, clean reason, AI columns, pain points
gold_feedback_pain_points   one row per response × pain point
```

## The survey file

12 columns: `Journey, Record ID, Completed, Month, CES Score, In Report Period, Reason (Q2), Other - Specify (Q3), Started, Last Modified, Survey Name, Source URL`.

- **CES Score** is the answer to *"It was easy to complete this task"*: 1 strongly disagree … 5 strongly agree.
  CES = `SUM(score) / COUNT(scores)`; bands: 4–5 agree, 3 neutral, 1–2 disagree.
- **Reason (Q2)** is asked only for scores 1–2. **Other – Specify (Q3)** appears only after "Others, Please Specify".
- Dates are day/month (`03/01/2026 14:04`), local time.
- **Source URL** comes in three shapes: Android (pipe-separated, 9 parts), iOS (slash-separated, 9 parts, customer type and segment swapped), or a placeholder / empty. Customer type and segment are therefore picked by value, not position.

## Masking (`fn_mask_pii`)

Applied to the open text in the same statement that writes bronze:

1. Arabic-Indic and Persian digits → 0–9 (otherwise `٠٥٠…` slips past the number rules)
2. e-mail addresses → `[EMAIL]`
3. UAE mobile numbers in any common format → `[MOBILE]`
4. any other run of 7+ digits → `[NUMBER]`

## Running it

```sql
-- new file
CALL `${PROJECT_ID}.${DATASET}.sp_run_pipeline`('gs://BUCKET/incoming/export.csv');
-- refresh, or retry AI calls that failed
CALL `${PROJECT_ID}.${DATASET}.sp_run_pipeline`(NULL);
```

The procedure tracks the current step; on any error it stops with `Pipeline FAILED at step <n>: <message>`. On success it returns one summary row: total responses, date range, CES, comments, comments still without AI results, comments with a pain point, files loaded.

## Tables at a glance

| Table | Grain | Rebuilt or appended |
|---|---|---|
| `bronze_file_metadata` | file | appended |
| `bronze_feedback_raw` | row of a loaded file | appended |
| `silver_feedback_clean` | Record ID | rebuilt |
| `silver_feedback_enriched` | comment × text version | appended (new text only) |
| `silver_feedback_pain_points` | comment × pain point | rebuilt |
| `gold_feedback_detail` | response | rebuilt |
| `gold_feedback_pain_points` | response × pain point | rebuilt |
| `ref_reason_map` | dropdown value | maintained by hand |
| `ref_pain_point_taxonomy` | pain point × version | published by the taxonomy scripts |
| `ref_embedding_model` | remote model | created once |
