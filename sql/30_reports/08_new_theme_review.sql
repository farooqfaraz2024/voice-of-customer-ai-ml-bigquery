-- =====================================================================
-- Monthly review: problems Gemini could not place in the taxonomy
-- Suggestions that matched no existing pain point (distance >= 0.25).
-- A growing theme here is the trigger for taxonomy version 2.
-- =====================================================================
DECLARE from_date DATE DEFAULT DATE_SUB(CURRENT_DATE(), INTERVAL 1 MONTH);

SELECT
  LOWER(e.new_pain_point)          AS suggested_pain_point,
  COUNT(*)                         AS comments,
  ARRAY_AGG(d.comment_english ORDER BY d.completed_date DESC LIMIT 3) AS examples
FROM `${PROJECT_ID}.${DATASET}.silver_feedback_enriched` AS e
JOIN `${PROJECT_ID}.${DATASET}.gold_feedback_detail`     AS d USING (feedback_id)
LEFT JOIN `${PROJECT_ID}.${DATASET}.silver_feedback_pain_points` AS p
  ON p.feedback_id = e.feedback_id AND p.match_method = 'nearest match'
WHERE e.new_pain_point IS NOT NULL
  AND p.feedback_id IS NULL
  AND d.completed_date >= from_date
GROUP BY suggested_pain_point
ORDER BY comments DESC;
