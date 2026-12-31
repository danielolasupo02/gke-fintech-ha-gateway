#!/usr/bin/env bash
# Phase 05: settings and helpers shared by the scripts in this folder.
# shellcheck disable=SC2034  # the variables are used by the scripts that source this file

PROJECT_ID="${1:-${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}}"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id>"; exit 1; }

CLUSTER="fintech-gateway-cluster"
REGION="us-central1"
NS="fintech-gateway"
APP="transaction-gateway"
POLICY="fintech-gateway-armor"
PHASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$PHASE_DIR/../.." && pwd)"
TF_DIR="$REPO_ROOT/terraform/phase-05"
INGRESS_FILE="$REPO_ROOT/k8s/base/ingress.yaml"
PASS=0; FAILED=0

pass() { printf '  [PASS] %s\n' "$*"; PASS=$((PASS+1)); }
fail() { printf '  [FAIL] %s\n' "$*"; FAILED=$((FAILED+1)); }
check() {  # check "<description>" "<expected>" "<actual>"
  if [[ "$2" == "$3" ]]; then pass "$(printf '%-26s %s' "$1" "$3")"
  else fail "$(printf '%-26s expected %s, got %s' "$1" "$2" "${3:-<empty>}")"; fi
}

k() { kubectl --context="gke_${PROJECT_ID}_${REGION}_${CLUSTER}" -n "$NS" "$@"; }
domain()      { awk '/domains:/ {getline; print $2; exit}' "$INGRESS_FILE"; }
gateway_ip()  { gcloud compute addresses describe fintech-gateway-ip --global --project="$PROJECT_ID" --format='value(address)'; }
cert_status() { k get managedcertificate "$APP" -o jsonpath='{.status.certificateStatus}' 2>/dev/null; }

# The API key goes to curl through a private file, so it never shows in the process list.
make_headers() {
  HEADERS="$(mktemp)"
  printf 'X-API-Key: %s\nContent-Type: application/json\n' \
    "$(gcloud secrets versions access latest --secret=gateway-api-key --project="$PROJECT_ID")" > "$HEADERS"
}
TX='{"amount":2500,"currency":"NGN"}'
status() { curl -s -m 15 -o /dev/null -w '%{http_code}' "$@"; }

gcloud container clusters get-credentials "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" >/dev/null 2>&1
