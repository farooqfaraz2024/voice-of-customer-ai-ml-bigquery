-- =====================================================================
-- Taxonomy discovery, step 4 of 5: human review
-- Suggest merges between clusters whose names mean the same thing, then
-- export a review sheet. A person decides for each cluster:
--   keep | merge (merge_into = cluster_id) | split | other
-- and uploads the decisions as ref_taxonomy_decisions.
-- =====================================================================

-- 4a. Embed the draft names and descriptions
CREATE TEMP TABLE name_emb AS
SELECT cluster_id, pain_point, category, comments, ml_generate_embedding_result AS embedding
FROM ML.GENERATE_EMBEDDING(
  MODEL `${PROJECT_ID}.${DATASET}.ref_embedding_model`,
  (SELECT cluster_id, pain_point, category, comments,
          CONCAT(pain_point, '. ', description) AS content
   FROM `${PROJECT_ID}.${DATASET}.ref_cluster_names_draft` WHERE status = ''),
  STRUCT('SEMANTIC_SIMILARITY' AS task_type, 768 AS output_dimensionality));

-- 4b. Review sheet: each cluster with its closest other cluster.
--     Distance below about 0.08 is usually the same problem; above it, check by eye.
CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_taxonomy_review`
OPTIONS (description = 'Taxonomy review sheet: draft clusters with their nearest neighbour and a suggested decision')
AS
SELECT
  a.cluster_id, a.pain_point, a.category, a.comments,
  b.cluster_id  AS nearest_cluster_id,
  b.pain_point  AS nearest_pain_point,
  ROUND(ML.DISTANCE(a.embedding, b.embedding, 'COSINE'), 3) AS distance,
  IF(ML.DISTANCE(a.embedding, b.embedding, 'COSINE') < 0.08 AND a.comments < b.comments,
     'merge', 'keep') AS suggested_decision
FROM name_emb AS a
JOIN name_emb AS b ON a.cluster_id != b.cluster_id
WHERE TRUE
QUALIFY ROW_NUMBER() OVER (PARTITION BY a.cluster_id
                           ORDER BY ML.DISTANCE(a.embedding, b.embedding, 'COSINE')) = 1;

SELECT * FROM `${PROJECT_ID}.${DATASET}.ref_taxonomy_review` ORDER BY distance;

-- 4c. After the review, load the decisions (CSV with these columns):
-- CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_taxonomy_decisions` (
--   cluster_id INT64, decision STRING, merge_into INT64,
--   final_pain_point STRING, final_category STRING, note STRING);
-- LOAD DATA INTO `${PROJECT_ID}.${DATASET}.ref_taxonomy_decisions`
-- FROM FILES (format = 'CSV', skip_leading_rows = 1, uris = ['gs://BUCKET/taxonomy_decisions_v1.csv']);
