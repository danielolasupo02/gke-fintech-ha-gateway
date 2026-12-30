#!/usr/bin/env bash
# Phase 01: negative tests. Each one passes only if the request is refused for the expected reason.
# Pod tests use a server-side dry run, so nothing is ever created.
# Usage: ./scripts/phase-01/failure_tests.sh [project-id]
set -uo pipefail

PROJECT_ID="${1:-${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}}"
CLUSTER="fintech-gateway-cluster"
REGION="us-central1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$(cd "$SCRIPT_DIR/../../terraform/phase-01" && pwd)"
CTX="gke_${PROJECT_ID}_${REGION}_${CLUSTER}"
PASS=0; FAILED=0

[[ -z "$PROJECT_ID" ]] && { echo "usage: $0 <project-id>"; exit 1; }

expect_rejected() {  # expect_rejected "<regex the error must match>" <command...>
  local pattern="$1" out rc reason; shift
  out="$("$@" 2>&1)"; rc=$?
  reason="$(grep -iE "$pattern" <<<"$out" | head -1 | sed -e 's/^[│ ]*//' -e 's/.*is forbidden: //' | cut -c1-150)"
  if [[ $rc -ne 0 && -n "$reason" ]]; then
    printf '  [PASS] refused: %s\n' "$reason"; PASS=$((PASS+1))
  else
    printf '  [FAIL] rc=%s: %s\n' "$rc" "$(tail -1 <<<"$out" | cut -c1-150)"; FAILED=$((FAILED+1))
  fi
}

try_pod() {  # try_pod <namespace> '<pod spec as JSON>'
  kubectl --context="$CTX" apply --dry-run=server -f - <<<"{\"apiVersion\":\"v1\",\"kind\":\"Pod\",
    \"metadata\":{\"name\":\"bad-pod\",\"namespace\":\"$1\"},\"spec\":$2}"
}

gcloud container clusters get-credentials "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" >/dev/null 2>&1
echo "Phase 01 failure tests against $CLUSTER"

echo; echo "T1: privileged container (refused by Autopilot)"
expect_rejected "denied by autogke-disallow-privilege" \
  try_pod default '{"containers":[{"name":"bad","image":"gcr.io/google-containers/pause:3.2","securityContext":{"privileged":true}}]}'

echo; echo "T2: Pod sharing the node's network and processes (refused by Pod Security Admission)"
expect_rejected "violates PodSecurity.*host namespaces" \
  try_pod fintech-gateway '{"hostNetwork":true,"hostPID":true,"containers":[{"name":"bad","image":"gcr.io/google-containers/pause:3.2"}]}'

echo; echo "T3: anonymous request for secrets from the control plane"
CA="$(mktemp)"; trap 'rm -f "$CA"' EXIT
gcloud container clusters describe "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" \
  --format='value(masterAuth.clusterCaCertificate)' | base64 -d > "$CA"
ENDPOINT="$(gcloud container clusters describe "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" --format='value(endpoint)')"
CODE="$(curl -s -m 15 -o /dev/null -w '%{http_code}' --cacert "$CA" "https://$ENDPOINT/api/v1/namespaces/default/secrets")"
if [[ "$CODE" == "401" || "$CODE" == "403" ]]; then
  echo "  [PASS] refused: HTTP $CODE"; PASS=$((PASS+1))
else
  echo "  [FAIL] expected HTTP 401 or 403, got $CODE"; FAILED=$((FAILED+1))
fi

echo; echo "T4: malformed project ID in Terraform"
expect_rejected "project_id must be 6-30 chars" \
  terraform -chdir="$TF_DIR" plan -input=false -lock=false -no-color -var project_id=BAD_ID

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
