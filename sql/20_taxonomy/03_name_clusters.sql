-- =====================================================================
-- Taxonomy discovery, step 3 of 5
-- Gemini Flash reads the most frequent phrases of each cluster and proposes
-- a pain-point name, a category from a fixed list and a description.
-- =====================================================================
CREATE OR REPLACE TABLE `${PROJECT_ID}.${DATASET}.ref_cluster_names_draft`
OPTIONS (description = 'Taxonomy discovery: draft name, category and description per cluster (Gemini Flash)')
AS
WITH top_phrases AS (
  SELECT
    cluster_id,
    SUM(times) AS comments,
    COUNT(*)   AS phrases,
    STRING_AGG(CONCAT(phrase, ' (', CAST(times AS STRING), ')'), '; '
               ORDER BY times DESC LIMIT 25) AS examples
  FROM `${PROJECT_ID}.${DATASET}.ref_phrase_clusters`
  GROUP BY cluster_id
)
SELECT
  cluster_id, comments, phrases, examples,
  ai.pain_point, ai.category, ai.description, ai.is_one_topic, ai.status
FROM (
  SELECT
    t.*,
    AI.GENERATE(
      CONCAT(
        'These problem phrases from telecom app customers were grouped together (count in brackets):\n',
        t.examples, '\n\n',
        '1. pain_point: a clear name for the shared problem, 3 to 7 words, written for a business reader.\n',
        '2. category: exactly one of: App and login, Payments and refunds, Billing and charges, ',
        'Plans and offers, Contracts and cancellation, Network and internet, Customer support, ',
        'Account and ID, Pricing, Home services, Other.\n',
        '3. description: one sentence saying which complaints belong here and which do not.\n',
        '4. is_one_topic: true if the phrases describe one problem, false if they mix several.'),
      connection_id => '${PROJECT_ID}.us.feedback_ai',
      endpoint => 'gemini-3.5-flash',
      output_schema => 'pain_point STRING, category STRING, description STRING, is_one_topic BOOL') AS ai
  FROM top_phrases AS t
);

-- Clusters that mix topics are candidates for a split in the review
SELECT cluster_id, comments, pain_point, category, is_one_topic, examples
FROM `${PROJECT_ID}.${DATASET}.ref_cluster_names_draft`
ORDER BY comments DESC;
