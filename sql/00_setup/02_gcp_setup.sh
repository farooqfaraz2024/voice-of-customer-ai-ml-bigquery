#!/usr/bin/env bash
# =====================================================================
# 02  Google Cloud setup: APIs, bucket, BigQuery -> Vertex AI connection
# Usage (Cloud Shell or any terminal with gcloud and bq):
#   PROJECT_ID=my-project BUCKET=my-bucket bash sql/00_setup/02_gcp_setup.sh
# =====================================================================
set -euo pipefail
: "${PROJECT_ID:?Set PROJECT_ID}"
: "${BUCKET:?Set BUCKET (globally unique bucket name)}"
LOCATION="US"
CONNECTION="feedback_ai"

gcloud config set project "$PROJECT_ID"

# APIs: BigQuery, BigQuery connections, Vertex AI (Gemini and embeddings)
gcloud services enable bigquery.googleapis.com bigqueryconnection.googleapis.com aiplatform.googleapis.com

# Bucket for incoming survey files (private, same region as the dataset)
gcloud storage buckets create "gs://$BUCKET" --location="$LOCATION" \
  --uniform-bucket-level-access --public-access-prevention || echo "Bucket already exists"

# Connection that lets BigQuery call Vertex AI
bq mk --connection --location="$LOCATION" --project_id="$PROJECT_ID" \
  --connection_type=CLOUD_RESOURCE "$CONNECTION" || echo "Connection already exists"

# Give the connection's service account permission to use Vertex AI
SA=$(bq show --format=json --connection "$PROJECT_ID.us.$CONNECTION" \
     | python3 -c "import json,sys; print(json.load(sys.stdin)['cloudResource']['serviceAccountId'])")
echo "Connection service account: $SA"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA" --role="roles/aiplatform.user" --condition=None > /dev/null
echo "Done. Wait about a minute before the first AI call: permissions take a moment."
