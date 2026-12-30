-- =====================================================================
-- Report: CES trend by week (change WEEK(MONDAY) to MONTH or DAY as needed)
-- No pre-built weekly tables: the period is chosen in the query.
-- =====================================================================
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';

SELECT
  DATE_TRUNC(completed_date, WEEK(MONDAY))               AS period,
  journey,
  COUNT(ces_score)                                       AS responses,
  ROUND(SUM(ces_score) / COUNT(ces_score), 2)            AS ces,
  ROUND(100 * COUNTIF(ces_band = 'Disagree') / COUNT(ces_score), 1) AS pct_disagree
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`
WHERE completed_date BETWEEN from_date AND to_date
GROUP BY period, journey
ORDER BY period, journey;
