-- =====================================================================
-- sp_enrich(): new or changed comments -> Gemini -> silver_feedback_enriched
-- One call per comment: translation, sentiment, intent, summary, pain points.
-- Only comments without a result for their current text are sent, so a
-- rerun retries failures and never pays twice for the same text.
-- =====================================================================
CREATE OR REPLACE PROCEDURE `${PROJECT_ID}.${DATASET}.sp_enrich`()
OPTIONS (description = 'Sends new or changed comments to Gemini: translation, sentiment, intent, pain points')
BEGIN
  INSERT INTO `${PROJECT_ID}.${DATASET}.silver_feedback_enriched`
  WITH taxonomy AS (
    SELECT
      STRING_AGG(CONCAT(pain_point_id, ': ', pain_point, ' - ', description), '\n' ORDER BY pain_point_id) AS list,
      MAX(taxonomy_version) AS version
    FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`
    WHERE taxonomy_version = (SELECT MAX(taxonomy_version)
                              FROM `${PROJECT_ID}.${DATASET}.ref_pain_point_taxonomy`)
  ),
  todo AS (
    SELECT c.feedback_id, c.text_hash, c.journey, c.screen_name, c.reason_q2, c.comment_masked
    FROM `${PROJECT_ID}.${DATASET}.silver_feedback_clean` AS c
    LEFT JOIN `${PROJECT_ID}.${DATASET}.silver_feedback_enriched` AS e
      ON e.feedback_id = c.feedback_id AND e.text_hash = c.text_hash
    WHERE c.has_comment AND e.feedback_id IS NULL
  ),
  results AS (
    SELECT
      t.feedback_id, t.text_hash, x.version,
      AI.GENERATE(
        CONCAT(
          'You analyse customer feedback for a telecom operator self-care app.\n',
          'Journey: ', IFNULL(t.journey, '-'), '. Screen: ', IFNULL(t.screen_name, '-'),
          '. Reason the customer chose: ', IFNULL(t.reason_q2, '-'), '.\n',
          'Comment: ', t.comment_masked, '\n\n',
          'Pain points (id: name - what it covers):\n', x.list, '\n\n',
          'Tasks:\n',
          '1. comment_en: if the comment is not in English, translate it to English; if it is already English, return an empty string.\n',
          '2. sentiment: exactly one of positive, negative, neutral, mixed. sentiment_confidence: 0 to 1.\n',
          '3. intent: exactly one of complaint, praise, question, request, churn_risk (the customer says they will leave or switch).\n',
          '4. summary_en: one short English sentence saying what the customer wants or complains about.\n',
          '5. pain_point_ids: the ids of every pain point the comment describes, exactly as written in the list, ',
          'e.g. "PP004" (always PP plus three digits). Empty list if it describes no problem.\n',
          '6. new_pain_point: if the comment describes a problem that no pain point covers, name it in 2 to 6 words; otherwise an empty string.'),
        connection_id => '${PROJECT_ID}.us.feedback_ai',
        endpoint => 'gemini-3.5-flash-lite',
        output_schema => '''comment_en STRING, sentiment STRING, sentiment_confidence FLOAT64,
                            intent STRING, summary_en STRING,
                            pain_point_ids ARRAY<STRING>, new_pain_point STRING'''
      ) AS ai
    FROM todo AS t
    CROSS JOIN taxonomy AS x
  )
  SELECT
    feedback_id,
    text_hash,
    NULLIF(TRIM(ai.comment_en), '')                                              AS comment_en,
    CASE WHEN LOWER(TRIM(ai.sentiment)) IN ('positive', 'negative', 'neutral', 'mixed')
         THEN LOWER(TRIM(ai.sentiment)) ELSE 'neutral' END                       AS sentiment,
    ai.sentiment_confidence,
    CASE WHEN LOWER(TRIM(ai.intent)) IN ('complaint', 'praise', 'question', 'request', 'churn_risk')
              THEN LOWER(TRIM(ai.intent))
         WHEN LOWER(TRIM(ai.intent)) = 'inquiry' THEN 'question'
         ELSE 'other' END                                                        AS intent,
    ai.summary_en,
    ai.pain_point_ids,
    NULLIF(TRIM(ai.new_pain_point), '')                                          AS new_pain_point,
    'gemini-3.5-flash-lite'                                                      AS model,
    'enrich_v2'                                                                  AS prompt_version,
    version                                                                      AS taxonomy_version,
    CURRENT_TIMESTAMP()                                                          AS enriched_at
  FROM results
  WHERE ai.status = '';   -- failed calls are not stored, so the next run retries them

  SELECT FORMAT('Enriched %d comments; %d comments still without enrichment',
                @@row_count,
                (SELECT COUNT(*)
                 FROM `${PROJECT_ID}.${DATASET}.silver_feedback_clean` AS c
                 LEFT JOIN `${PROJECT_ID}.${DATASET}.silver_feedback_enriched` AS e
                   ON e.feedback_id = c.feedback_id AND e.text_hash = c.text_hash
                 WHERE c.has_comment AND e.feedback_id IS NULL)) AS message;
END;
