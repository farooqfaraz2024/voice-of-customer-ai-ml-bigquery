-- =====================================================================
-- Taxonomy discovery, step 5 of 5: publish the approved version
-- Builds ref_pain_point_taxonomy (PP001...) from the review decisions and
-- embeds each description so new suggestions can be matched later.
-- Change the version number and approver for every new version.
-- =====================================================================
DECLARE new_version INT64  DEFAULT 1;
DECLARE approver    STRING DEFAULT 'analytics lead';

-- 5a. Final pain points: kept clusters, plus anything merged or split into a new name
CREATE TEMP TABLE final_points AS
SELECT
  d.final_pain_point AS pain_point,
  ANY_VALUE(d.final_category) AS category,
  -- description of the largest cluster behind this pain point
  ARRAY_AGG(n.description ORDER BY n.comments DESC LIMIT 1)[OFFSET(0)] AS description
FROM `${PROJECT_ID}.${DATASET}.ref_taxonomy_decisions` AS d
JOIN `${PROJECT_ID}.${DATASET}.ref_cluster_names_draft` AS n USING (cluster_id)
WHERE d.decision IN ('keep', 'merge', 'split') AND d.final_pain_point IS NOT NULL
GROUP BY d.final_pain_point;

-- 5b. Remove a previous copy of this version (makes the script safe to rerun)
DELETE FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy` WHERE taxonomy_version = new_version;

-- 5c. Publish with stable ids and embeddings
INSERT INTO `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`
  (pain_point_id, pain_point, category, description, taxonomy_version, approved_on, approved_by, embedding)
SELECT
  FORMAT('PP%03d', ROW_NUMBER() OVER (ORDER BY category, pain_point)) AS pain_point_id,
  pain_point, category, description,
  new_version, CURRENT_DATE(), approver,
  ml_generate_embedding_result
FROM ML.GENERATE_EMBEDDING(
  MODEL `${PROJECT_ID}.${DATASET}.ref_embedding_model`,
  (SELECT pain_point, category, description,
          CONCAT(pain_point, '. ', description) AS content
   FROM final_points),
  STRUCT('SEMANTIC_SIMILARITY' AS task_type, 768 AS output_dimensionality));

SELECT pain_point_id, pain_point, category, description
FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`
WHERE taxonomy_version = new_version
ORDER BY pain_point_id;

-- From here the regular pipeline takes over:
-- CALL `${PROJECT_ID}.${DATASET}.sp_run_pipeline`(NULL);
