-- =====================================================================
-- Report: why customers found it difficult (the Q2 dropdown)
-- Q2 is asked only for scores 1-2, so this is the main "why" for every
-- difficult response; the AI pain points explain the "Other" share.
-- =====================================================================
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';

SELECT
  journey,
  reason_group,
  reason,
  COUNT(*)                                                         AS responses,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY journey), 1) AS pct_of_journey
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`
WHERE completed_date BETWEEN from_date AND to_date
  AND ces_band = 'Disagree'
  AND reason IS NOT NULL
GROUP BY journey, reason_group, reason
ORDER BY journey, responses DESC;
