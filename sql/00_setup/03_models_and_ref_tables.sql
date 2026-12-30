-- =====================================================================
-- 03  Embedding model, reference tables and the enrichment table
-- Placeholders: ${PROJECT_ID}, ${DATASET}
-- Needs the connection from 02_gcp_setup.sh (${PROJECT_ID}.us.feedback_ai)
-- =====================================================================

-- Remote model: Gemini text embeddings (768 dimensions are requested at call time)
CREATE OR REPLACE MODEL `${PROJECT_ID}.${DATASET}.ref_embedding_model`
REMOTE WITH CONNECTION `${PROJECT_ID}.us.feedback_ai`
OPTIONS (endpoint = 'gemini-embedding-001');

-- Clean names and groups for the dropdown reason (Q2)
CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_reason_map` (
  reason_raw   STRING,
  reason       STRING,
  reason_group STRING
)
OPTIONS (description = 'Ref: Q2 dropdown values mapped to a clean reason and a reason group');

INSERT INTO `${PROJECT_ID}.${DATASET}.ref_reason_map` (reason_raw, reason, reason_group) VALUES
  ('Not user friendly',            'Not user friendly',      'Ease of use'),
  ('Too many steps',               'Too many steps',         'Ease of use'),
  ('Could not find what I needed', 'Hard to find',           'Ease of use'),
  ('Information not clear',        'Information not clear',  'Information'),
  ('Payment issue',                'Payment issue',          'Payments'),
  ('Technical error',              'Technical error',        'Service'),
  ('Others, Please Specify',       'Other (see comment)',    'Other');

-- The approved pain-point taxonomy (filled by sql/20_taxonomy/05_publish_taxonomy.sql)
CREATE TABLE IF NOT EXISTS `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy` (
  pain_point_id    STRING,
  pain_point       STRING,
  category         STRING,
  description      STRING,
  taxonomy_version INT64,
  approved_on      DATE,
  approved_by      STRING,
  embedding        ARRAY<FLOAT64>
)
OPTIONS (description = 'Ref: approved pain points (PP001...), versioned; embedding used for nearest-match');

-- One row per comment and text version: Gemini results
CREATE TABLE IF NOT EXISTS `${PROJECT_ID}.${DATASET}.silver_feedback_enriched` (
  feedback_id          STRING,
  text_hash            STRING,
  comment_en           STRING,
  sentiment            STRING,
  sentiment_confidence FLOAT64,
  intent               STRING,
  summary_en           STRING,
  pain_point_ids       ARRAY<STRING>,
  new_pain_point       STRING,
  model                STRING,
  prompt_version       STRING,
  taxonomy_version     INT64,
  enriched_at          TIMESTAMP
)
PARTITION BY DATE(enriched_at)
CLUSTER BY feedback_id
OPTIONS (description = 'Silver: Gemini translation, sentiment, intent, summary and pain points per comment');
