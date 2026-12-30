-- =====================================================================
-- Report: CES by platform, app version and customer type
-- Spots a bad app release or a segment that struggles more than others.
-- =====================================================================
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';

SELECT
  platform,
  app_version,
  customer_type,
  COUNT(ces_score)                                       AS responses,
  ROUND(SUM(ces_score) / COUNT(ces_score), 2)            AS ces,
  ROUND(100 * COUNTIF(ces_band = 'Disagree') / COUNT(ces_score), 1) AS pct_disagree
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`
WHERE completed_date BETWEEN from_date AND to_date
GROUP BY platform, app_version, customer_type
HAVING responses >= 30            -- ignore groups too small to compare
ORDER BY ces;
