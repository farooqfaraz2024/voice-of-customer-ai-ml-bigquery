-- =====================================================================
-- Taxonomy discovery, step 1 of 5 (one-off, rerun for a new version)
-- Gemini reads every comment and lists the problems it describes as short
-- English phrases. No keyword lists: the vocabulary comes from customers.
-- Run sp_load_file and sp_build_silver first.
-- =====================================================================
CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_comment_extract`
OPTIONS (description = 'Taxonomy discovery: English text and problem phrases per comment (Gemini Flash-Lite)')
AS
SELECT
  feedback_id,
  text_hash,
  ai.comment_en,
  ai.problems,
  ai.status,
  'extract_v1' AS prompt_version,
  CURRENT_TIMESTAMP() AS extracted_at
FROM (
  SELECT
    c.feedback_id,
    c.text_hash,
    AI.GENERATE(
      CONCAT(
        'Customer comment from a telecom self-care app survey (journey: ', IFNULL(c.journey, '-'), '):\n',
        c.comment_masked, '\n\n',
        '1. comment_en: the comment in English (translate if needed, keep the meaning).\n',
        '2. problems: every distinct problem the customer describes, each as a short neutral English phrase ',
        'of 2 to 6 words, e.g. "payment failed", "OTP not received". Empty list if there is no problem.'),
      connection_id => '${PROJECT_ID}.us.feedback_ai',
      endpoint => 'gemini-3.5-flash-lite',
      output_schema => 'comment_en STRING, problems ARRAY<STRING>') AS ai
  FROM `${PROJECT_ID}.${DATASET}.silver_feedback_clean` AS c
  WHERE c.has_comment
);

-- Check: failures (rerun those rows if any), comments with no problem, phrase count
SELECT
  COUNT(*)                                   AS comments,
  COUNTIF(status != '')                      AS failed,
  COUNTIF(ARRAY_LENGTH(problems) = 0)        AS no_problem,
  SUM(ARRAY_LENGTH(problems))                AS phrases
FROM `${PROJECT_ID}.${DATASET}.ref_comment_extract`;
