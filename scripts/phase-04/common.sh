#!/usr/bin/env bash
# Phase 04: settings and helpers shared by the scripts in this folder.
# shellcheck disable=SC2034  # the variables are used by the scripts that source this file

PROJECT_ID="${1:-${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}}"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id>"; exit 1; }

CLUSTER="fintech-gateway-cluster"
REGION="us-central1"
NS="fintech-gateway"
APP="transaction-gateway"
PHASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$PHASE_DIR/../.." && pwd)"
PASS=0; FAILED=0

pass() { printf '  [PASS] %s\n' "$*"; PASS=$((PASS+1)); }
fail() { printf '  [FAIL] %s\n' "$*"; FAILED=$((FAILED+1)); }
check() {  # check "<description>" "<expected>" "<actual>"
  if [[ "$2" == "$3" ]]; then pass "$(printf '%-26s %s' "$1" "$3")"
  else fail "$(printf '%-26s expected %s, got %s' "$1" "$2" "${3:-<empty>}")"; fi
}

k() { kubectl --context="gke_${PROJECT_ID}_${REGION}_${CLUSTER}" -n "$NS" "$@"; }
replicas()  { k get deploy "$APP" -o jsonpath='{.spec.replicas}'; }
available() { k get deploy "$APP" -o jsonpath='{.status.availableReplicas}'; }

gcloud container clusters get-credentials "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" >/dev/null 2>&1
