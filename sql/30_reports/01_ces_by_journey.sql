-- =====================================================================
-- Report: CES overall and by journey, for any period
-- CES = SUM(score) / COUNT(scores) on the 1-5 scale; bands: 4-5 agree, 3 neutral, 1-2 disagree
-- =====================================================================
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';

SELECT
  IFNULL(journey, 'All journeys')                        AS journey,
  COUNT(ces_score)                                       AS responses,
  ROUND(SUM(ces_score) / COUNT(ces_score), 2)            AS ces,
  ROUND(100 * COUNTIF(ces_band = 'Agree')    / COUNT(ces_score), 1) AS pct_agree,
  ROUND(100 * COUNTIF(ces_band = 'Neutral')  / COUNT(ces_score), 1) AS pct_neutral,
  ROUND(100 * COUNTIF(ces_band = 'Disagree') / COUNT(ces_score), 1) AS pct_disagree
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`
WHERE completed_date BETWEEN from_date AND to_date
GROUP BY ROLLUP (journey)
ORDER BY journey IS NOT NULL, ces;
