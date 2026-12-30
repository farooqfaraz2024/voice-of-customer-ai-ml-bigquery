# Voice of the customer: AI/ML feedback analytics in BigQuery

Turns a customer effort survey (CES) into answers a product team can act on: **how hard each journey is, why customers struggle, and what exactly goes wrong**, in English and Arabic, without a single keyword list.

Everything runs inside **Google BigQuery**: SQL for the data layers, **Gemini** for reading the comments, **embeddings + BigQuery ML k-means** for discovering the pain points, and **vector search** for matching new problems. One command processes a new survey file end to end.

> This repo is a public rebuild of a pipeline I designed for a telecom operator's self-care app. All data here is **synthetic**, and all project, dataset and bucket names are placeholders.

![Dashboard overview](docs/images/dashboard_overview.png)

---

## The problem

In-app CES surveys ask *"It was easy to complete this task"* on a 1–5 scale. Low scores get a dropdown reason, and "Other" opens a free-text box. The score is easy to report; the comments are not:

- They arrive every week, in **English, Arabic and a mix of both**.
- Customers type **phone numbers and e-mails** into them.
- The old approach (keyword lists maintained by hand) missed new issues and broke on spelling, slang and Arabic.

## What this pipeline does

| Step | How |
|---|---|
| Load a weekly CSV and **mask personal data** before it is stored | `LOAD DATA` + a SQL masking function (e-mails, UAE mobiles, long digit runs, Arabic-Indic digits) |
| Clean, type and deduplicate; split the app's Source URL into platform, app version, customer type, screen | SQL, latest version per Record ID |
| **Translate, score sentiment and intent, summarise** each comment | Gemini Flash-Lite via `AI.GENERATE` with a typed output schema |
| **Discover the pain points** from customers' own words (one-off, then monthly review) | Gemini phrase extraction → Gemini embeddings → BigQuery ML k-means → Gemini naming → human review |
| **Tag every comment** with pain points from the approved taxonomy | Gemini picks IDs; IDs are repaired; new suggestions are matched by `VECTOR_SEARCH` |
| Publish two reporting tables; any period is a `WHERE` on the date | gold detail table + gold pain-point table |

```sql
-- the whole weekly run
CALL `${PROJECT_ID}.${DATASET}.sp_run_pipeline`('gs://BUCKET/incoming/survey_export.csv');
```

---

## Architecture

```mermaid
flowchart LR
    A[Survey CSV<br/>weekly export] -->|upload| B[(Cloud Storage<br/>incoming/)]
    B -->|sp_load_file<br/>LOAD DATA + fn_mask_pii| C[bronze_feedback_raw<br/>masked text, full history]
    C -->|sp_build_silver<br/>parse, split URL, dedupe| D[silver_feedback_clean]
    D -->|sp_enrich<br/>Gemini Flash-Lite| E[silver_feedback_enriched<br/>translation, sentiment,<br/>intent, pain point IDs]
    T[ref_pain_point_taxonomy<br/>approved, versioned] -.prompt.-> E
    E -->|sp_assign_pain_points<br/>ID repair + VECTOR_SEARCH| F[silver_feedback_pain_points]
    D --> G[gold_feedback_detail]
    E --> G
    F --> H[gold_feedback_pain_points]
    G --> H
    G --> R[Reports and dashboard]
    H --> R

    subgraph discovery [Taxonomy discovery: first run, then monthly review]
      D2[comments] --> X1[Gemini: problem phrases] --> X2[Gemini embeddings] --> X3[BigQuery ML k-means] --> X4[Gemini: name clusters] --> X5[Human review] --> T
    end
```

One dataset, layered by table prefix: `bronze_` raw, `silver_` clean and enriched, `ref_` reference and models, `gold_` reporting. Details: **[docs/architecture.md](docs/architecture.md)**.

---

## AI and ML models

| Model | Where | Used for | Why this one |
|---|---|---|---|
| **Gemini 3.5 Flash-Lite** (`AI.GENERATE`, typed output) | every new comment; taxonomy phrase extraction | translation, sentiment, intent, summary, pain-point IDs | cheapest Gemini that follows a strict schema; bulk work |
| **Gemini 3.5 Flash** | taxonomy discovery only | naming clusters, writing pain-point descriptions | better wording for a few hundred calls |
| **gemini-embedding-001** (remote model, 768 dims) | phrases, cluster names, taxonomy, new suggestions | semantic similarity, clustering input | multilingual; task types `CLUSTERING` and `SEMANTIC_SIMILARITY` |
| **BigQuery ML k-means** (cosine, k-means++) | taxonomy discovery | grouping thousands of phrases into candidate pain points | runs in SQL; Davies-Bouldin index to choose k |
| **`VECTOR_SEARCH`** (cosine, threshold 0.25) | every run | mapping Gemini's "new pain point" to the closest approved one | keeps the taxonomy stable without losing new signals |

Prompts, guardrails, cost and the discovery method: **[docs/ai-ml-models.md](docs/ai-ml-models.md)**.

---

## Reports

All reports read the two gold tables and take a date range; there are no pre-built daily, weekly or monthly tables.

| Report | Answers | SQL |
|---|---|---|
| CES by journey | Which journeys are hardest? | [`01_ces_by_journey.sql`](sql/30_reports/01_ces_by_journey.sql) |
| CES trend | Did a release or incident change effort? | [`02_ces_trend.sql`](sql/30_reports/02_ces_trend.sql) |
| Low-score reasons | Why did customers find it difficult? | [`03_low_score_reasons.sql`](sql/30_reports/03_low_score_reasons.sql) |
| Top pain points | What goes wrong, in customers' words? | [`04_top_pain_points.sql`](sql/30_reports/04_top_pain_points.sql) |
| Pain point × journey | Where does each problem show up? | [`05_pain_point_by_journey.sql`](sql/30_reports/05_pain_point_by_journey.sql) |
| Comment drill-down | Show me the comments behind a number | [`06_comment_drilldown.sql`](sql/30_reports/06_comment_drilldown.sql) |
| Platform and customer type | Is one app version or segment struggling? | [`07_ces_by_platform_and_customer.sql`](sql/30_reports/07_ces_by_platform_and_customer.sql) |
| New-theme review | What is Gemini seeing that the taxonomy lacks? | [`08_new_theme_review.sql`](sql/30_reports/08_new_theme_review.sql) |

Screenshots and how to read each one: **[docs/reports.md](docs/reports.md)**.

---

## Try the dashboard (no cloud account needed)

```bash
git clone https://github.com/farooqfaraz2024/voice-of-customer-ai-ml-bigquery.git
cd voice-of-customer-ai-ml-bigquery
pip install -r dashboard/requirements.txt
python3 scripts/generate_synthetic_data.py    # 20,000 synthetic survey responses
python3 scripts/build_demo_outputs.py         # demo gold tables (AI columns simulated)
streamlit run dashboard/app.py
```

The demo data contains a planted story: a payment-gateway incident in May–June. Watch the weekly CES dip and "Payment failed or declined" rise to the top of the pain points.

> The demo builds the gold tables in pandas and **simulates** the Gemini columns (the synthetic comments come from known themes). In BigQuery, the same columns come from the models above.

## Run the real pipeline on Google Cloud

```bash
# 1. APIs, bucket, BigQuery -> Vertex AI connection
PROJECT_ID=my-project BUCKET=my-bucket bash sql/00_setup/02_gcp_setup.sh

# 2. Fill in the placeholders
PROJECT_ID=my-project DATASET=feedback_demo bash scripts/render_sql.sh   # -> build/sql/
```

Then run the rendered files in the BigQuery console in this order:

1. `00_setup/01_…` and `00_setup/03_…`: dataset, bronze tables, masking function, embedding model, reference tables
2. `10_pipeline/*`: creates the six procedures
3. `CALL sp_load_file('gs://…/synthetic_feedback.csv'); CALL sp_build_silver();`
4. `20_taxonomy/01…05`: discover and approve the pain points (first run only)
5. `CALL sp_run_pipeline(NULL);`, then for every new file `CALL sp_run_pipeline('gs://…/new_file.csv');`

---

## Repo structure

```
├── sql/
│   ├── 00_setup/       dataset, bronze tables, masking UDF, GCP setup, models, ref tables
│   ├── 10_pipeline/    sp_load_file, sp_build_silver, sp_enrich, sp_assign_pain_points, sp_build_gold, sp_run_pipeline
│   ├── 20_taxonomy/    one-off pain-point discovery: extract, embed + k-means, name, review, publish
│   └── 30_reports/     report queries
├── scripts/            synthetic data generator, demo gold builder, placeholder renderer
├── dashboard/          Streamlit + Plotly dashboard
├── data/               synthetic survey file and demo gold tables
└── docs/               architecture, AI/ML models, reports
```

## Privacy by design

- Personal data in comments is masked **on load**; the unmasked staging copy is truncated at the end of every load.
- Only masked text is sent to Gemini. Customer identifiers are hashed in the source and kept out of the gold tables.
- The dataset, connection and Vertex AI calls stay in one region.

## Author

**Faraz**, digital analytics lead ([LinkedIn](https://www.linkedin.com/in/muhammadfarooqfaraz/)). Built with BigQuery, Gemini, BigQuery ML, Python, Streamlit and Plotly.

Licensed under the [MIT License](LICENSE).
