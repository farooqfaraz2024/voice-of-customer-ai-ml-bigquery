-- =====================================================================
-- sp_build_gold(): silver -> the two reporting tables
--   gold_feedback_detail       one row per survey response
--   gold_feedback_pain_points  one row per response x pain point
-- No daily/weekly/monthly tables: reports filter on completed_date and
-- group by whatever period they need.
-- =====================================================================
CREATE OR REPLACE PROCEDURE `${PROJECT_ID}.${DATASET}.sp_build_gold`()
OPTIONS (description = 'Rebuilds gold_feedback_detail and gold_feedback_pain_points from silver')
BEGIN
  -- 1. One row per feedback: every survey response, with AI results where there is a comment
  CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.gold_feedback_detail`
  PARTITION BY week_start
  CLUSTER BY journey, platform
  OPTIONS (description = 'Gold: one row per feedback with CES band, clean reason, AI results and pain points. Filter on completed_date for any period.')
  AS
  WITH latest AS (
    SELECT e.*
    FROM `${PROJECT_ID}.${DATASET}.silver_feedback_enriched` AS e
    JOIN `${PROJECT_ID}.${DATASET}.silver_feedback_clean` AS c
      USING (feedback_id, text_hash)
    WHERE TRUE
    QUALIFY ROW_NUMBER() OVER (PARTITION BY e.feedback_id ORDER BY e.enriched_at DESC) = 1
  ),
  pains AS (
    SELECT
      feedback_id,
      STRING_AGG(DISTINCT pain_point, ', ' ORDER BY pain_point) AS pain_points,
      STRING_AGG(DISTINCT category,   ', ' ORDER BY category)   AS pain_categories,
      COUNT(*)                                                  AS pain_point_count
    FROM `${PROJECT_ID}.${DATASET}.silver_feedback_pain_points`
    GROUP BY feedback_id
  )
  SELECT
    c.feedback_id,
    c.week_start,
    DATE(c.completed_at, 'Asia/Dubai')                          AS completed_date,
    DATE_TRUNC(DATE(c.completed_at, 'Asia/Dubai'), MONTH)       AS month,
    c.journey,
    c.survey_name,
    c.ces_score,
    CASE WHEN c.ces_score >= 4 THEN 'Agree'
         WHEN c.ces_score = 3  THEN 'Neutral'
         WHEN c.ces_score <= 2 THEN 'Disagree' END              AS ces_band,
    c.reason_q2,
    IFNULL(r.reason, c.reason_q2)                               AS reason,
    r.reason_group,
    c.has_comment,
    c.language,
    c.comment_masked,
    IF(c.has_comment, IFNULL(e.comment_en, c.comment_masked), NULL) AS comment_english,
    e.summary_en,
    e.sentiment,
    e.intent,
    p.pain_points,
    p.pain_categories,
    IFNULL(p.pain_point_count, 0)                               AS pain_point_count,
    c.platform,
    c.os_version,
    c.app_version,
    c.customer_type,
    c.segment,
    c.journey_code,
    c.screen_name,
    c.survey_seconds
  FROM `${PROJECT_ID}.${DATASET}.silver_feedback_clean` AS c
  LEFT JOIN latest AS e USING (feedback_id)
  LEFT JOIN pains  AS p USING (feedback_id)
  LEFT JOIN `${PROJECT_ID}.${DATASET}.ref_reason_map` AS r
    ON r.reason_raw = c.reason_q2;

  -- 2. One row per feedback x pain point, for pain-point reports
  CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.gold_feedback_pain_points`
  PARTITION BY week_start
  CLUSTER BY category, pain_point_id
  OPTIONS (description = "Gold: one row per feedback x pain point. Count DISTINCT feedback_id for the number of customers.")
  AS
  SELECT
    p.pain_point_id,
    p.pain_point,
    p.category,
    p.match_method,
    d.feedback_id,
    d.week_start,
    d.completed_date,
    d.month,
    d.journey,
    d.survey_name,
    d.ces_score,
    d.ces_band,
    d.reason,
    d.reason_group,
    d.language,
    d.comment_english,
    d.summary_en,
    d.sentiment,
    d.intent,
    d.platform,
    d.app_version,
    d.customer_type,
    d.segment,
    d.screen_name
  FROM `${PROJECT_ID}.${DATASET}.silver_feedback_pain_points` AS p
  JOIN `${PROJECT_ID}.${DATASET}.gold_feedback_detail`        AS d USING (feedback_id);

  SELECT FORMAT('Gold rebuilt: detail %d rows, pain points %d rows',
                (SELECT COUNT(*) FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`),
                (SELECT COUNT(*) FROM `${PROJECT_ID}.${DATASET}.gold_feedback_pain_points`)) AS message;
END;
