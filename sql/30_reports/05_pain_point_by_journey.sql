-- =====================================================================
-- Report: pain point x journey matrix (feeds a heatmap)
-- =====================================================================
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';

SELECT
  category,
  pain_point,
  journey,
  COUNT(DISTINCT feedback_id) AS comments
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_pain_points`
WHERE completed_date BETWEEN from_date AND to_date
GROUP BY category, pain_point, journey
ORDER BY category, pain_point, comments DESC;
