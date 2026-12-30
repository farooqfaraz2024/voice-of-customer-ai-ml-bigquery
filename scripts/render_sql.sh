#!/usr/bin/env bash
# Fill in the placeholders and write ready-to-run copies to build/sql/
# Usage: PROJECT_ID=my-project DATASET=feedback_demo bash scripts/render_sql.sh
set -euo pipefail
: "${PROJECT_ID:?Set PROJECT_ID}"
DATASET="${DATASET:-feedback_demo}"
rm -rf build/sql
find sql -name '*.sql' | while read -r f; do
  out="build/$f"; mkdir -p "$(dirname "$out")"
  sed -e "s/\${PROJECT_ID}/$PROJECT_ID/g" -e "s/\${DATASET}/$DATASET/g" "$f" > "$out"
done
echo "Rendered $(find build/sql -name '*.sql' | wc -l | tr -d ' ') files to build/sql for $PROJECT_ID.$DATASET"
echo "Order: 00_setup (01, 03) -> 10_pipeline -> CALL sp_load_file + sp_build_silver -> 20_taxonomy (first time) -> CALL sp_run_pipeline(NULL)"
