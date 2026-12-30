-- =====================================================================
-- 01  Dataset, bronze tables and the PII masking function
-- Placeholders: ${PROJECT_ID}, ${DATASET}  (scripts/render_sql.sh fills them in)
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS `${PROJECT_ID}.${DATASET}`
OPTIONS (location = 'US',
         description = 'Voice-of-customer pipeline: bronze_, silver_, ref_, gold_ tables in one dataset');

-- Which files were loaded, and when (stops a file being loaded twice)
CREATE TABLE IF NOT EXISTS `${PROJECT_ID}.${DATASET}.bronze_file_metadata` (
  file_id    STRING    NOT NULL,
  file_name  STRING,
  gcs_uri    STRING,
  file_size  INT64,
  row_count  INT64,
  loaded_at  TIMESTAMP,
  status     STRING
)
OPTIONS (description = 'Bronze: one row per loaded file');

-- Landing table: raw CSV text for the few seconds of a load, emptied afterwards
CREATE TABLE IF NOT EXISTS `${PROJECT_ID}.${DATASET}.bronze_feedback_staging` (
  journey STRING, record_id STRING, completed STRING, month STRING,
  ces_score STRING, in_report_period STRING, reason_q2 STRING, other_specify_q3 STRING,
  started STRING, last_modified STRING, survey_name STRING, source_url STRING
)
OPTIONS (description = 'Bronze staging: unmasked CSV rows, truncated at the end of every load');

-- Permanent raw history: every row ever loaded, open text already masked
CREATE TABLE IF NOT EXISTS `${PROJECT_ID}.${DATASET}.bronze_feedback_raw` (
  file_id STRING, loaded_at TIMESTAMP,
  journey STRING, record_id STRING, completed STRING, month STRING,
  ces_score STRING, in_report_period STRING, reason_q2 STRING, other_specify_q3_masked STRING,
  started STRING, last_modified STRING, survey_name STRING, source_url STRING
)
PARTITION BY DATE(loaded_at)
CLUSTER BY file_id
OPTIONS (description = 'Bronze: all loaded rows as text, Q3 masked for e-mails, mobile numbers and long digit runs');

-- Masks personal data customers type into the open text
--   1. Arabic-Indic and Persian digits -> 0-9, so masked numbers cannot slip through
--   2. e-mail addresses             -> [EMAIL]
--   3. UAE mobile numbers           -> [MOBILE]  (05x, 9715x, +971 5x, 00971 5x, with spaces or dashes)
--   4. any other run of 7+ digits   -> [NUMBER]  (account, card or ID numbers)
CREATE OR REPLACE FUNCTION `${PROJECT_ID}.${DATASET}.fn_mask_pii`(txt STRING)
RETURNS STRING
OPTIONS (description = 'Masks e-mails, UAE mobile numbers and 7+ digit runs in free text')
AS (
  REGEXP_REPLACE(
    REGEXP_REPLACE(
      REGEXP_REPLACE(
        TRANSLATE(txt, '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
        r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[EMAIL]'),
      r'(\+|00)?(971[\s-]?0?|0)5[0-9]([\s-]?[0-9]){7}', '[MOBILE]'),
    r'[0-9]{7,}', '[NUMBER]')
);

-- Quick check: every line except the last should come back masked
SELECT original, `${PROJECT_ID}.${DATASET}.fn_mask_pii`(original) AS masked
FROM UNNEST([
  'call me on 050 000 0000',
  'my number is +971 55 000 0000',
  'رقمي ٠٥٠٠٠٠٠٠٠٠',
  'my email is customer@example.com',
  'account 1234567890 please check',
  'payment failed twice'
]) AS original;
