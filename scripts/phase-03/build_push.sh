#!/usr/bin/env bash
# Phase 03: build the gateway image (unit tests run inside the build) and push it.
# Tags are immutable, so a changed image needs a new tag and a new newTag in kustomization.yaml.
# Usage: ./scripts/phase-03/build_push.sh <project-id> [tag]
set -euo pipefail

PROJECT_ID="${1:-${PROJECT_ID:-}}"
TAG="${2:-v1}"
HOST="us-central1-docker.pkg.dev"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id> [tag]"; exit 1; }
IMAGE="$HOST/$PROJECT_ID/gateway/transaction-gateway:$TAG"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if gcloud artifacts docker images describe "$IMAGE" >/dev/null 2>&1; then
  echo "$IMAGE already exists, nothing to do"
  exit 0
fi

gcloud auth configure-docker "$HOST" --quiet
docker build --platform=linux/amd64 -t "$IMAGE" "$REPO_ROOT/app"
docker push "$IMAGE"
gcloud artifacts docker images describe "$IMAGE" --format='value(image_summary.digest)'
