-- =====================================================================
-- sp_assign_pain_points(): latest enrichment -> silver_feedback_pain_points
-- One row per comment x pain point:
--   gemini        id returned in the correct PPnnn format
--   id repaired   short id such as 24 or PP24, padded to PP024
--   nearest match Gemini's "new pain point" matched to the closest existing
--                 pain point by embedding (cosine distance < 0.25)
-- =====================================================================
CREATE OR REPLACE PROCEDURE `${PROJECT_ID}.${DATASET}.sp_assign_pain_points`()
OPTIONS (description = 'Rebuilds silver_feedback_pain_points: one row per comment x pain point, from the latest enrichment')
BEGIN
  -- 1. Latest enrichment per comment (only if the comment text has not changed since)
  CREATE TEMP TABLE latest AS
  SELECT e.*
  FROM `${PROJECT_ID}.${DATASET}.silver_feedback_enriched` AS e
  JOIN `${PROJECT_ID}.${DATASET}.silver_feedback_clean` AS c
    USING (feedback_id, text_hash)
  WHERE TRUE
  QUALIFY ROW_NUMBER() OVER (PARTITION BY e.feedback_id ORDER BY e.enriched_at DESC) = 1;

  -- 2. Embed the "new pain point" suggestions (small: only comments that have one)
  CREATE TEMP TABLE new_points AS
  SELECT feedback_id, ml_generate_embedding_result AS embedding
  FROM ML.GENERATE_EMBEDDING(
    MODEL `${PROJECT_ID}.${DATASET}.ref_embedding_model`,
    (SELECT feedback_id, new_pain_point AS content FROM latest WHERE new_pain_point IS NOT NULL),
    STRUCT('SEMANTIC_SIMILARITY' AS task_type, 768 AS output_dimensionality)
  )
  WHERE ml_generate_embedding_status = '';

  -- 3. Rebuild the table
  CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.silver_feedback_pain_points`
  CLUSTER BY pain_point_id
  OPTIONS (description = 'Silver: one row per comment x pain point (Gemini ids, repaired ids, nearest match for new suggestions)')
  AS
  WITH tax AS (
    SELECT pain_point_id, pain_point, category, taxonomy_version
    FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`
    WHERE taxonomy_version = (SELECT MAX(taxonomy_version)
                              FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`)
  ),
  from_ids AS (
    SELECT
      l.feedback_id,
      CASE
        WHEN REGEXP_CONTAINS(UPPER(TRIM(raw_id)), r'^PP\d{3}$') THEN UPPER(TRIM(raw_id))
        ELSE CONCAT('PP', LPAD(REGEXP_EXTRACT(UPPER(TRIM(raw_id)), r'^(?:PP)?(\d{2,3})$'), 3, '0'))
      END AS pain_point_id,
      IF(REGEXP_CONTAINS(UPPER(TRIM(raw_id)), r'^PP\d{3}$'), 'gemini', 'id repaired') AS match_method,
      CAST(NULL AS FLOAT64) AS match_distance,
      IF(REGEXP_CONTAINS(UPPER(TRIM(raw_id)), r'^PP\d{3}$'), 1, 2) AS priority
    FROM latest AS l, UNNEST(l.pain_point_ids) AS raw_id
  ),
  from_new AS (
    SELECT
      query.feedback_id,
      base.pain_point_id,
      'nearest match' AS match_method,
      distance        AS match_distance,
      3               AS priority
    FROM VECTOR_SEARCH(
      (SELECT pain_point_id, embedding
       FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`
       WHERE taxonomy_version = (SELECT MAX(taxonomy_version)
                                 FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`)),
      'embedding',
      TABLE new_points,
      'embedding',
      top_k => 1,
      distance_type => 'COSINE')
    WHERE distance < 0.25
  ),
  combined AS (
    SELECT * FROM from_ids WHERE pain_point_id IS NOT NULL
    UNION ALL
    SELECT * FROM from_new
  )
  SELECT
    c.feedback_id,
    c.pain_point_id,
    t.pain_point,
    t.category,
    c.match_method,
    c.match_distance,
    t.taxonomy_version,
    CURRENT_TIMESTAMP() AS assigned_at
  FROM combined AS c
  JOIN tax AS t USING (pain_point_id)          -- drops any id that is not in the taxonomy
  WHERE TRUE
  QUALIFY ROW_NUMBER() OVER (PARTITION BY c.feedback_id, c.pain_point_id ORDER BY c.priority) = 1;

  SELECT FORMAT('Pain points rebuilt: %d rows for %d comments (gemini %d, id repaired %d, nearest match %d)',
                COUNT(*), COUNT(DISTINCT feedback_id),
                COUNTIF(match_method = 'gemini'),
                COUNTIF(match_method = 'id repaired'),
                COUNTIF(match_method = 'nearest match')) AS message
  FROM `${PROJECT_ID}.${DATASET}.silver_feedback_pain_points`;
END;
