-- =====================================================================
-- sp_load_file(file_uri): one CSV from Cloud Storage -> bronze
-- Masks the open text on the way in; refuses a file that was already loaded.
-- =====================================================================
CREATE OR REPLACE PROCEDURE `${PROJECT_ID}.${DATASET}.sp_load_file`(file_uri STRING)
OPTIONS (description = 'Loads one feedback CSV from GCS into bronze, masking Q3. Skips files already loaded.')
BEGIN
  DECLARE fid     STRING    DEFAULT GENERATE_UUID();
  DECLARE load_ts TIMESTAMP DEFAULT CURRENT_TIMESTAMP();
  DECLARE n_rows  INT64;

  -- 1. Never load the same file twice
  IF EXISTS (
    SELECT 1 FROM `${PROJECT_ID}.${DATASET}.bronze_file_metadata`
    WHERE gcs_uri = file_uri AND status = 'loaded'
  ) THEN
    SELECT FORMAT('Skipped: %s was already loaded', file_uri) AS message;
    RETURN;
  END IF;

  -- 2. CSV into staging; 12 columns, by position (the header names contain brackets)
  EXECUTE IMMEDIATE FORMAT("""
    LOAD DATA OVERWRITE `${PROJECT_ID}.${DATASET}.bronze_feedback_staging` (
      journey STRING, record_id STRING, completed STRING, month STRING,
      ces_score STRING, in_report_period STRING, reason_q2 STRING, other_specify_q3 STRING,
      started STRING, last_modified STRING, survey_name STRING, source_url STRING
    )
    FROM FILES (
      format = 'CSV',
      uris = ['%s'],
      skip_leading_rows = 1,
      allow_quoted_newlines = TRUE,
      encoding = 'UTF-8'
    )
  """, file_uri);

  SET n_rows = (SELECT COUNT(*) FROM `${PROJECT_ID}.${DATASET}.bronze_feedback_staging`);

  -- 3. Staging into bronze, masking Q3 on the way
  INSERT INTO `${PROJECT_ID}.${DATASET}.bronze_feedback_raw`
    (file_id, loaded_at, journey, record_id, completed, month, ces_score, in_report_period,
     reason_q2, other_specify_q3_masked, started, last_modified, survey_name, source_url)
  SELECT
    fid, load_ts, journey, record_id, completed, month, ces_score, in_report_period,
    reason_q2,
    `${PROJECT_ID}.${DATASET}.fn_mask_pii`(other_specify_q3),
    started, last_modified, survey_name, source_url
  FROM `${PROJECT_ID}.${DATASET}.bronze_feedback_staging`;

  -- 4. Record the file
  INSERT INTO `${PROJECT_ID}.${DATASET}.bronze_file_metadata`
    (file_id, file_name, gcs_uri, file_size, row_count, loaded_at, status)
  VALUES (fid, REGEXP_EXTRACT(file_uri, r'[^/]+$'), file_uri, NULL, n_rows, load_ts, 'loaded');

  -- 5. Remove the unmasked copy
  TRUNCATE TABLE `${PROJECT_ID}.${DATASET}.bronze_feedback_staging`;

  SELECT FORMAT('Loaded %d rows from %s (file_id %s)', n_rows, file_uri, fid) AS message;
END;
