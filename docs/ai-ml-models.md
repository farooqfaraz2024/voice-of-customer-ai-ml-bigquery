# AI and ML models

Two jobs need AI, and they use it differently:

1. **Discovery** (first run, then a monthly review): find out *which* problems customers describe, without a keyword list.
2. **Tagging** (every run): read each new comment and attach the approved pain points, plus translation, sentiment and intent.

All models are called from SQL through one BigQuery connection to Vertex AI.

## 1. Discovering the pain-point taxonomy

Keyword lists only find what someone already thought of. Here the vocabulary comes from the comments themselves:

| Step | Model | What happens | Script |
|---|---|---|---|
| Extract | Gemini 3.5 Flash-Lite | Each comment → English text + a list of short neutral problem phrases (*"payment failed"*, *"OTP not received"*). Arabic and mixed comments end up in the same English vocabulary. | `20_taxonomy/01_extract_problems.sql` |
| Embed | gemini-embedding-001, task `CLUSTERING`, 768 dims | Every distinct phrase becomes a vector; similar meanings sit close together even with different words. | `02_embed_and_cluster.sql` |
| Cluster | BigQuery ML k-means, cosine distance, k-means++ | Phrases grouped for k = 40, 60, 80, 100; the Davies-Bouldin index (lower is better) picks k. Too many clusters is deliberate: merging is easier than splitting. | `02_embed_and_cluster.sql` |
| Name | Gemini 3.5 Flash | The 25 most frequent phrases of each cluster → a business-readable name, a category from a fixed list, a one-sentence scope, and a flag if the cluster mixes topics. | `03_name_clusters.sql` |
| Review | embeddings, task `SEMANTIC_SIMILARITY` + a person | Each cluster is paired with its nearest neighbour; below about 0.08 cosine distance they usually mean the same thing. A reviewer marks keep / merge / split / other. | `04_review_merges.sql` |
| Publish | gemini-embedding-001 | Approved pain points get stable IDs (`PP001`…), a version number, and an embedding of their description. | `05_publish_taxonomy.sql` |

The human review is the point where the business owns the taxonomy: the model proposes, a person approves.

## 2. Tagging every comment (`sp_enrich`)

One `AI.GENERATE` call per new comment, with a **typed output schema** so the result lands directly in columns:

```
comment_en STRING, sentiment STRING, sentiment_confidence FLOAT64,
intent STRING, summary_en STRING, pain_point_ids ARRAY<STRING>, new_pain_point STRING
```

The prompt gives Gemini the journey, the screen, the dropdown reason, the masked comment and the full approved taxonomy (`id: name - scope`). It asks for:

- `comment_en`: English translation, empty if already English
- `sentiment`: positive / negative / neutral / mixed, with confidence
- `intent`: complaint / praise / question / request / churn_risk
- `summary_en`: one sentence
- `pain_point_ids`: every matching ID, written exactly as `PP` + three digits
- `new_pain_point`: a 2–6 word name if the problem is not in the list

### Guardrails

| Risk | Guardrail |
|---|---|
| Labels outside the allowed list | `CASE` maps anything unexpected to `neutral` / `other`; `inquiry` → `question` |
| IDs written as `24` or `PP24` | repaired to `PP024`; anything else dropped; final join to the taxonomy drops unknown IDs |
| A new problem that fits nothing | Gemini's `new_pain_point` is embedded and matched with `VECTOR_SEARCH`; matches under 0.25 cosine distance are kept as "nearest match", the rest feed the monthly new-theme review |
| Failed calls | rows with a non-empty `status` are not stored, so the next run retries them |
| Paying twice | a comment is sent again only when its `text_hash` changes |
| Personal data reaching the model | only masked text is ever sent |
| Taxonomy changes | the prompt and the matching always use the newest approved version; each row records `taxonomy_version` and `prompt_version` |

## 3. Why these models

| Model | Choice over | Reason |
|---|---|---|
| Gemini 3.5 Flash-Lite | larger Gemini models | The task is short, structured and repetitive; Flash-Lite follows the schema reliably at the lowest price. |
| Gemini 3.5 Flash | Flash-Lite | Naming and describing clusters is a few hundred calls where wording quality matters. |
| gemini-embedding-001 | older text embeddings | Multilingual and supports task types, so the same model serves clustering and similarity. |
| BigQuery ML k-means | Python clustering outside BigQuery | Runs where the data is, in SQL, and is reproducible by anyone with the scripts. |
| VECTOR_SEARCH | asking Gemini to re-tag | Deterministic, cheap and auditable (the distance is stored). |

## 4. Cost

Prices per 1M tokens (Vertex AI list prices at the time of writing; the batch rate applies in BigQuery):

| Model | Input | Output |
|---|---|---|
| Gemini 3.5 Flash-Lite | $0.15 | $1.25 |
| Gemini 3.5 Flash | $0.75 | $4.50 |

A tagging call is roughly 2,000 input tokens (most of it the taxonomy list) and 150 output tokens, so **about $5 per 10,000 comments** before batch discounts. Discovery is a one-off of similar size. Embeddings, k-means and vector search add cents. SQL processing for the bronze → gold rebuild is a few hundred MB per run.

## 5. Checking quality

- `sp_run_pipeline` reports comments still without AI results and comments without any pain point.
- `silver_feedback_pain_points.match_method` shows how each tag was made (gemini / id repaired / nearest match) and `match_distance` for vector matches.
- `30_reports/08_new_theme_review.sql` lists problems the taxonomy does not cover; a growing theme triggers taxonomy version 2.
- For a formal accuracy figure, label a random sample of 200 comments by hand and compare with `pain_point_ids`.
