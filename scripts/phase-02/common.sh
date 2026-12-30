#!/usr/bin/env bash
# Phase 02: settings and helpers shared by verify_secrets.sh and failure_tests.sh.
# shellcheck disable=SC2034  # the variables are used by the scripts that source this file

PROJECT_ID="${1:-${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}}"
[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id>"; exit 1; }

CLUSTER="fintech-gateway-cluster"
REGION="us-central1"
NS="fintech-gateway"
SECRET="gateway-api-key"
PHASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$PHASE_DIR/../.." && pwd)"
TF_DIR="$REPO_ROOT/terraform/phase-02"
PASS=0; FAILED=0

pass() { printf '  [PASS] %s\n' "$*"; PASS=$((PASS+1)); }
fail() { printf '  [FAIL] %s\n' "$*"; FAILED=$((FAILED+1)); }

k() { kubectl --context="gke_${PROJECT_ID}_${REGION}_${CLUSTER}" -n "$NS" "$@"; }

start_pod() {  # start_pod <name> <service account>
  k delete pod "$1" --ignore-not-found >/dev/null 2>&1
  sed -e "s/__NAME__/$1/" -e "s/__KSA__/$2/" "$PHASE_DIR/pod.yaml.tmpl" | k apply -f - >/dev/null
}

stop_pod() { k delete pod "$1" --ignore-not-found --wait=false >/dev/null 2>&1; }

# Hashes are compared and printed, never the secret itself.
live_hash()  { gcloud secrets versions access latest --secret="$SECRET" --project="$PROJECT_ID" | sha256sum | cut -c1-16; }
mount_hash() { k exec "$1" -- sha256sum /var/secrets/api-key 2>/dev/null | cut -c1-16; }

gcloud container clusters get-credentials "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" >/dev/null 2>&1
