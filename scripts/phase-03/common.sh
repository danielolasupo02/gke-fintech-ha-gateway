#!/usr/bin/env bash
# Phase 03: settings and helpers shared by verify_gateway.sh and failure_tests.sh.
# shellcheck disable=SC2034  # the variables are used by the scripts that source this file

PROJECT_ID="${1:-${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}}"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id>"; exit 1; }

CLUSTER="fintech-gateway-cluster"
REGION="us-central1"
NS="fintech-gateway"
APP="transaction-gateway"
PHASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$PHASE_DIR/../.." && pwd)"
TF_DIR="$REPO_ROOT/terraform/phase-03"
PASS=0; FAILED=0

pass() { printf '  [PASS] %s\n' "$*"; PASS=$((PASS+1)); }
fail() { printf '  [FAIL] %s\n' "$*"; FAILED=$((FAILED+1)); }
check() {  # check "<description>" "<expected>" "<actual>"
  if [[ "$2" == "$3" ]]; then pass "$(printf '%-26s %s' "$1" "$3")"
  else fail "$(printf '%-26s expected %s, got %s' "$1" "$2" "${3:-<empty>}")"; fi
}

k() { kubectl --context="gke_${PROJECT_ID}_${REGION}_${CLUSTER}" -n "$NS" "$@"; }

start_client() {
  k delete pod test-client --ignore-not-found >/dev/null 2>&1
  k apply -f "$PHASE_DIR/client-pod.yaml" >/dev/null
  k wait pod/test-client --for=condition=Ready --timeout=600s >/dev/null 2>&1 && return 0
  echo "  test client did not start:"
  k get events --field-selector involvedObject.name=test-client | tail -3 | cut -c1-300
  return 1
}
stop_client() { k delete pod test-client --ignore-not-found --wait=false >/dev/null 2>&1; }

in_client() { k exec test-client -- bash -c "$1" 2>/dev/null; }

# Request sent from inside the cluster. $KEY is read in the Pod and never printed.
# shellcheck disable=SC2016
SEND='curl -s -m 5 -X POST -H "X-API-Key: ${KEY-$(cat /var/secrets/api-key)}" -d "{\"amount\":2500,\"currency\":\"NGN\"}"'

gcloud container clusters get-credentials "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" >/dev/null 2>&1
