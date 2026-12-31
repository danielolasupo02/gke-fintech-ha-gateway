#!/usr/bin/env bash
# Phase 05: verify the public endpoint from outside the cluster. Read-only.
# Usage: ./scripts/phase-05/verify_edge.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-05/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
make_headers; trap 'rm -f "$HEADERS"' EXIT
D="$(domain)"

echo "Phase 05 verification for https://$D"
echo "Run at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo; echo "Load balancer"
check "address"     "$(gateway_ip)" "$(k get ingress "$APP" -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
check "certificate" "Active" "$(cert_status)"
BACKENDS="$(k get ingress "$APP" -o json | jq -r '.metadata.annotations["ingress.kubernetes.io/backends"] // "{}"')"
check "backend health" "HEALTHY" "$(jq -r '[.[]] | unique | join(",")' <<<"$BACKENDS")"
MISSING=0; COUNT=0
for b in $(jq -r 'keys[]' <<<"$BACKENDS"); do
  COUNT=$((COUNT+1))
  P="$(gcloud compute backend-services describe "$b" --global --project="$PROJECT_ID" --format='value(securityPolicy.basename())')"
  [[ "$P" == "$POLICY" ]] || MISSING=$((MISSING+1))
done
if (( COUNT > 0 && MISSING == 0 )); then pass "$(printf '%-26s %s on %s of %s backends' "Cloud Armor" "$POLICY" "$COUNT" "$COUNT")"
else fail "$(printf '%-26s missing on %s of %s backends' "Cloud Armor" "$MISSING" "$COUNT")"; fi

echo; echo "From the internet"
BODY="$(curl -s -m 15 -X POST -H "@$HEADERS" -d "$TX" "https://$D/v1/transactions")"
check "transaction over HTTPS" "APPROVED" "$(jq -r .status <<<"$BODY" 2>/dev/null)"
echo "  $BODY"
check "plain HTTP" "301 https" \
  "$(curl -s -m 15 -o /dev/null -w '%{http_code} %{redirect_url}' "http://$D/v1/transactions" | sed 's#://.*##')"
check "health endpoint hidden" "404" "$(status "https://$D/readyz")"

echo; echo "Terraform"
terraform -chdir="$TF_DIR" plan -input=false -lock=false -detailed-exitcode >/dev/null 2>&1
check "plan exit code (no drift)" "0" "$?"

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
