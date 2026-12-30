-- =====================================================================
-- Report: top pain points from the open comments
-- Count DISTINCT feedback_id: one comment can describe several pain points.
-- =====================================================================
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';

SELECT
  pain_point_id,
  pain_point,
  category,
  COUNT(DISTINCT feedback_id)                               AS comments,
  ROUND(100 * COUNT(DISTINCT feedback_id) /
        (SELECT COUNTIF(has_comment) FROM `${PROJECT_ID}.${DATASET}.gold_feedback_detail`
         WHERE completed_date BETWEEN from_date AND to_date), 1) AS pct_of_comments,
  ROUND(AVG(ces_score), 2)                                  AS avg_ces,
  COUNTIF(intent = 'churn_risk')                            AS churn_risk_comments,
  STRING_AGG(DISTINCT journey, ', ')                        AS journeys
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_pain_points`
WHERE completed_date BETWEEN from_date AND to_date
GROUP BY pain_point_id, pain_point, category
ORDER BY comments DESC
LIMIT 20;
