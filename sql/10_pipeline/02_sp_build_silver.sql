-- =====================================================================
-- sp_build_silver(): bronze -> silver_feedback_clean
-- Typed columns, Source URL split into device/app/customer fields,
-- latest version per Record ID. Rebuilt in full each run (seconds).
-- =====================================================================
CREATE OR REPLACE PROCEDURE `${PROJECT_ID}.${DATASET}.sp_build_silver`()
OPTIONS (description = 'Rebuilds silver_feedback_clean from bronze: typed, Source URL split, latest version per Record ID')
BEGIN
  CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.silver_feedback_clean`
  PARTITION BY week_start
  CLUSTER BY journey, platform
  OPTIONS (description = 'Silver: one row per Record ID, typed, Source URL split, latest version only')
  AS
  WITH base AS (
    SELECT
      r.*,
      SAFE.PARSE_TIMESTAMP('%d/%m/%Y %H:%M', completed,     'Asia/Dubai') AS completed_at,
      SAFE.PARSE_TIMESTAMP('%d/%m/%Y %H:%M', started,       'Asia/Dubai') AS started_at,
      SAFE.PARSE_TIMESTAMP('%d/%m/%Y %H:%M', last_modified, 'Asia/Dubai') AS last_modified_at,
      -- Android sends a pipe-separated string, iOS a slash-separated one
      CASE
        WHEN source_url LIKE '%|%' THEN SPLIT(source_url, '|')
        WHEN source_url LIKE '%/%' THEN SPLIT(source_url, '/')
        ELSE []
      END AS url_parts
    FROM `${PROJECT_ID}.${DATASET}.bronze_feedback_raw` AS r
  ),
  latest AS (
    SELECT * FROM base
    WHERE TRUE
    QUALIFY ROW_NUMBER() OVER (
      PARTITION BY record_id ORDER BY last_modified_at DESC, loaded_at DESC) = 1
  )
  SELECT
    record_id                                                   AS feedback_id,
    journey,
    survey_name,
    completed_at,
    DATE_TRUNC(DATE(completed_at, 'Asia/Dubai'), WEEK(MONDAY))  AS week_start,
    month                                                       AS month_source,
    started_at,
    last_modified_at,
    TIMESTAMP_DIFF(completed_at, started_at, SECOND)            AS survey_seconds,
    SAFE_CAST(ces_score AS INT64)                               AS ces_score,
    NULLIF(TRIM(reason_q2), '')                                 AS reason_q2,
    NULLIF(TRIM(other_specify_q3_masked), '')                   AS comment_masked,
    NULLIF(TRIM(other_specify_q3_masked), '') IS NOT NULL       AS has_comment,
    CASE
      WHEN NULLIF(TRIM(other_specify_q3_masked), '') IS NULL THEN NULL
      WHEN REGEXP_CONTAINS(other_specify_q3_masked, r'[\x{0600}-\x{06FF}]')
       AND REGEXP_CONTAINS(other_specify_q3_masked, r'[A-Za-z]') THEN 'mixed'
      WHEN REGEXP_CONTAINS(other_specify_q3_masked, r'[\x{0600}-\x{06FF}]') THEN 'ar'
      ELSE 'en'
    END                                                         AS language,
    TO_HEX(SHA256(IFNULL(other_specify_q3_masked, '')))         AS text_hash,
    CASE
      WHEN STARTS_WITH(url_parts[SAFE_OFFSET(0)], 'iOS')     THEN 'iOS'
      WHEN STARTS_WITH(url_parts[SAFE_OFFSET(0)], 'Android') THEN 'Android'
      ELSE 'Unknown'
    END                                                         AS platform,
    url_parts[SAFE_OFFSET(0)]                                   AS device_raw,
    url_parts[SAFE_OFFSET(1)]                                   AS os_version,
    url_parts[SAFE_OFFSET(2)]                                   AS app_version_raw,
    -- 8.43 -> 8.4.3
    REGEXP_REPLACE(url_parts[SAFE_OFFSET(2)], r'^(\d+)\.(\d)(\d)$', r'\1.\2.\3') AS app_version,
    url_parts[SAFE_OFFSET(3)]                                   AS app_name,
    -- Customer type and segment swap places between iOS and Android, so pick them by value
    CASE
      WHEN url_parts[SAFE_OFFSET(4)] IN ('Postpaid', 'Prepaid', 'Mixed', 'Fixed') THEN url_parts[SAFE_OFFSET(4)]
      WHEN url_parts[SAFE_OFFSET(5)] IN ('Postpaid', 'Prepaid', 'Mixed', 'Fixed') THEN url_parts[SAFE_OFFSET(5)]
      WHEN 'NotLoggedIn' IN (url_parts[SAFE_OFFSET(4)], url_parts[SAFE_OFFSET(5)])  THEN 'Not logged in'
      WHEN ARRAY_LENGTH(url_parts) > 0                                              THEN 'Unknown'
    END                                                         AS customer_type,
    CASE
      WHEN url_parts[SAFE_OFFSET(4)] IN ('Consumer', 'Enterprise') THEN url_parts[SAFE_OFFSET(4)]
      WHEN url_parts[SAFE_OFFSET(5)] IN ('Consumer', 'Enterprise') THEN url_parts[SAFE_OFFSET(5)]
      WHEN 'NotLoggedIn' IN (url_parts[SAFE_OFFSET(4)], url_parts[SAFE_OFFSET(5)]) THEN 'Not logged in'
      WHEN ARRAY_LENGTH(url_parts) > 0                                             THEN 'Unknown'
    END                                                         AS segment,
    url_parts[SAFE_OFFSET(6)]                                   AS journey_code,
    url_parts[SAFE_OFFSET(7)]                                   AS screen_name,
    NULLIF(url_parts[SAFE_OFFSET(8)], '-')                      AS customer_hash,
    source_url                                                  AS source_url_raw,
    file_id,
    loaded_at
  FROM latest;

  SELECT FORMAT('Silver rebuilt: %d rows',
                (SELECT COUNT(*) FROM `${PROJECT_ID}.${DATASET}.silver_feedback_clean`)) AS message;
END;
