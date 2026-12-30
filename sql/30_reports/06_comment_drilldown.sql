-- =====================================================================
-- Report: read the comments behind one pain point (English, masked)
-- =====================================================================
DECLARE from_date  DATE   DEFAULT '2026-01-01';
DECLARE to_date    DATE   DEFAULT '2026-09-30';
DECLARE pain_id    STRING DEFAULT 'PP001';

SELECT
  completed_date,
  journey,
  ces_score,
  sentiment,
  intent,
  summary_en,
  comment_english,
  platform,
  app_version,
  customer_type
FROM `${PROJECT_ID}.${DATASET}.gold_feedback_pain_points`
WHERE completed_date BETWEEN from_date AND to_date
  AND pain_point_id = pain_id
ORDER BY completed_date DESC
LIMIT 200;
