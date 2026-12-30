#!/usr/bin/env bash
# Phase 04: build the load generator with Cloud Build, so nothing is pushed from Cloud Shell.
# Usage: ./scripts/phase-04/build_loadgen.sh <project-id>
set -euo pipefail

PROJECT_ID="${1:-${PROJECT_ID:-}}"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id>"; exit 1; }
IMAGE="us-central1-docker.pkg.dev/$PROJECT_ID/gateway/loadgen:v1"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

gcloud artifacts repositories describe gateway --location=us-central1 --project="$PROJECT_ID" >/dev/null
if gcloud artifacts docker images describe "$IMAGE" >/dev/null 2>&1; then
  echo "$IMAGE already exists, nothing to do"
  exit 0
fi
gcloud builds submit "$REPO_ROOT/tools/loadgen" --tag "$IMAGE" --project="$PROJECT_ID"
