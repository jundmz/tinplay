#!/usr/bin/env bash
# Send a string to the /predict endpoint.
#   ./scripts/predict.sh "i absolutely love this"
# Env: PREDICT_URL (default http://127.0.0.1:8000/predict)
set -euo pipefail

TEXT="${1:-i love this}"
URL="${PREDICT_URL:-http://127.0.0.1:8000/predict}"

curl -fsS -X POST "$URL" \
  -H 'content-type: application/json' \
  --data "{\"text\":\"${TEXT}\"}"
echo
