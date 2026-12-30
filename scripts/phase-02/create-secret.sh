#!/usr/bin/env bash
# Phase 02: create the gateway API key in Secret Manager, or add a new version with --rotate.
# The value is random, is never printed, and is piped in so it stays out of shell history.
# Usage: ./scripts/phase-02/create-secret.sh <project-id> [--rotate]
set -euo pipefail

PROJECT_ID="${1:-${PROJECT_ID:-}}"
SECRET="gateway-api-key"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id> [--rotate]"; exit 1; }

new_value() { printf '%s' "$(openssl rand -hex 32)"; }

if ! gcloud secrets describe "$SECRET" --project="$PROJECT_ID" >/dev/null 2>&1; then
  new_value | gcloud secrets create "$SECRET" --project="$PROJECT_ID" \
    --replication-policy=automatic --labels=workload=fintech-gateway --data-file=-
elif [[ "${2:-}" == "--rotate" ]]; then
  new_value | gcloud secrets versions add "$SECRET" --project="$PROJECT_ID" --data-file=-
else
  echo "Secret $SECRET already exists, nothing to do (use --rotate to add a version)"
fi
