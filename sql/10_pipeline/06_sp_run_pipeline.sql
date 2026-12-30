-- =====================================================================
-- sp_run_pipeline(file_uri): the one command to run when a file arrives
--   CALL `${PROJECT_ID}.${DATASET}.sp_run_pipeline`('gs://BUCKET/incoming/file.csv');
--   CALL `${PROJECT_ID}.${DATASET}.sp_run_pipeline`(NULL);   -- refresh / retry AI only
-- =====================================================================
CREATE OR REPLACE PROCEDURE `${PROJECT_ID}.${DATASET}.sp_run_pipeline`(file_uri STRING)
OPTIONS (description = 'Runs the full feedback pipeline: load file -> silver -> AI enrichment -> pain points -> gold. Pass NULL to refresh without a new file.')
BEGIN
  DECLARE step    STRING    DEFAULT 'start';
  DECLARE started TIMESTAMP DEFAULT CURRENT_TIMESTAMP();

  BEGIN
    -- 1. Load the new file (skipped when file_uri is NULL)
    IF file_uri IS NOT NULL THEN
      IF EXISTS (
        SELECT 1 FROM `${PROJECT_ID}.${DATASET}.bronze_file_metadata`
        WHERE gcs_uri = file_uri AND status = 'loaded'
      ) THEN
        SELECT FORMAT('Stopped: %s was already loaded. Nothing was changed.', file_uri) AS message;
        RETURN;
      END IF;
      SET step = '1 load file';
      CALL `${PROJECT_ID}.${DATASET}.sp_load_file`(file_uri);
    END IF;

    SET step = '2 silver';
    CALL `${PROJECT_ID}.${DATASET}.sp_build_silver`();

    SET step = '3 AI enrichment';
    CALL `${PROJECT_ID}.${DATASET}.sp_enrich`();

    SET step = '4 pain points';
    CALL `${PROJECT_ID}.${DATASET}.sp_assign_pain_points`();

    SET step = '5 gold';
    CALL `${PROJECT_ID}.${DATASET}.sp_build_gold`();

  EXCEPTION WHEN ERROR THEN
    RAISE USING MESSAGE = FORMAT('Pipeline FAILED at step %s: %s', step, @@error.message);
  END;

  -- 6. Summary
  SELECT
    FORMAT('Pipeline finished in %d seconds', TIMESTAMP_DIFF(CURRENT_TIMESTAMP(), started, SECOND)) AS message,
    COUNT(*)                                                      AS total_feedbacks,
    MIN(completed_date)                                           AS first_date,
    MAX(completed_date)                                           AS last_date,
    ROUND(AVG(ces_score), 2)                                      AS ces_overall,
    COUNTIF(has_comment)                                          AS comments,
    COUNTIF(has_comment AND sentiment IS NULL)                    AS comments_without_ai,
    COUNTIF(pain_point_count > 0)                                 AS comments_with_pain_point,
    (SELECT COUNT(*) FROM `${PROJECT_ID}.${DATASET}.bronze_file_metadata`
     WHERE status = 'loaded')                                     AS files_loaded
  FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`;
END;
