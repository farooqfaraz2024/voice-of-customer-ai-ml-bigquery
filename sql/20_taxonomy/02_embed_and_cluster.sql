-- =====================================================================
-- Taxonomy discovery, step 2 of 5
-- Embed every distinct problem phrase and group similar phrases with k-means.
-- =====================================================================

-- 2a. Distinct phrases, how often they occur, and their embeddings
CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_pain_phrases`
OPTIONS (description = 'Taxonomy discovery: distinct problem phrases with Gemini embeddings (task CLUSTERING)')
AS
WITH phrases AS (
  SELECT
    LOWER(TRIM(p)) AS phrase,
    COUNT(*) AS times,
    ARRAY_AGG(DISTINCT feedback_id LIMIT 50) AS feedback_ids
  FROM `${PROJECT_ID}.${DATASET}.ref_comment_extract`, UNNEST(problems) AS p
  WHERE status = '' AND TRIM(p) != ''
  GROUP BY phrase
)
SELECT
  phrase, times, feedback_ids,
  ml_generate_embedding_result AS embedding,
  ml_generate_embedding_status AS status
FROM ML.GENERATE_EMBEDDING(
  MODEL `${PROJECT_ID}.${DATASET}.ref_embedding_model`,
  (SELECT phrase, times, feedback_ids, phrase AS content FROM phrases),
  STRUCT('CLUSTERING' AS task_type, 768 AS output_dimensionality)
);

-- 2b. Train k-means for several cluster counts (BigQuery ML allows up to 100)
--     Cosine distance suits text embeddings; embeddings are already normalised.
FOR k IN (SELECT n FROM UNNEST([40, 60, 80, 100]) AS n) DO
  EXECUTE IMMEDIATE FORMAT("""
    CREATE OR REPLACE MODEL `${PROJECT_ID}.${DATASET}.ref_kmeans_k%d`
    OPTIONS (model_type = 'KMEANS', num_clusters = %d, distance_type = 'COSINE',
             kmeans_init_method = 'KMEANS++', standardize_features = FALSE)
    AS SELECT embedding FROM `${PROJECT_ID}.${DATASET}.ref_pain_phrases` WHERE status = ''
  """, k.n, k.n);
END FOR;

-- 2c. Compare: lower Davies-Bouldin index = tighter, better separated clusters
SELECT 40 AS k, * FROM ML.EVALUATE(MODEL `${PROJECT_ID}.${DATASET}.ref_kmeans_k40`)
UNION ALL SELECT 60,  * FROM ML.EVALUATE(MODEL `${PROJECT_ID}.${DATASET}.ref_kmeans_k60`)
UNION ALL SELECT 80,  * FROM ML.EVALUATE(MODEL `${PROJECT_ID}.${DATASET}.ref_kmeans_k80`)
UNION ALL SELECT 100, * FROM ML.EVALUATE(MODEL `${PROJECT_ID}.${DATASET}.ref_kmeans_k100`)
ORDER BY k;

-- 2d. Assign every phrase to a cluster with the chosen model (here k = 100;
--     too many clusters is fine, the review step merges duplicates)
CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_phrase_clusters`
OPTIONS (description = 'Taxonomy discovery: phrase -> k-means cluster')
AS
SELECT
  phrase, times, feedback_ids,
  CENTROID_ID AS cluster_id,
  (SELECT MIN(d.DISTANCE) FROM UNNEST(NEAREST_CENTROIDS_DISTANCE) AS d) AS distance_to_centre
FROM ML.PREDICT(
  MODEL `${PROJECT_ID}.${DATASET}.ref_kmeans_k100`,
  (SELECT phrase, times, feedback_ids, embedding
   FROM `${PROJECT_ID}.${DATASET}.ref_pain_phrases` WHERE status = ''));
