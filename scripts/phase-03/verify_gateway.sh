#!/usr/bin/env bash
# Phase 03: verify the deployment, then restart it under traffic and count failed requests.
# Usage: ./scripts/phase-03/verify_gateway.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-03/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
trap stop_client EXIT

echo "Phase 03 verification for project: $PROJECT_ID"
echo "Run at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo; echo "Manifests"
if OUT="$(k apply -k "$REPO_ROOT/k8s/base" --dry-run=server 2>&1)"; then pass "accepted by the live Kubernetes API"
else fail "rejected: $(grep -i error <<<"$OUT" | head -1 | cut -c1-200)"; fi

echo; echo "Deployment"
k rollout status "deploy/$APP" --timeout=600s >/dev/null 2>&1
D="$(k get deploy "$APP" -o json)"
c() { jq -r ".spec.template.spec.containers[0]$1" <<<"$D"; }
check "gateway Pods available"  "3" "$(jq -r '.status.availableReplicas // 0' <<<"$D")"
check "engine Pods available"   "2" "$(k get deploy transaction-engine -o jsonpath='{.status.availableReplicas}')"
check "requests (cpu/memory)"   "250m/256Mi" "$(c .resources.requests.cpu)/$(c .resources.requests.memory)"
check "readiness and liveness"  "/readyz /healthz" "$(c .readinessProbe.httpGet.path) $(c .livenessProbe.httpGet.path)"
ZONES="$(for n in $(k get pods -l "app.kubernetes.io/name=$APP" -o jsonpath='{.items[*].spec.nodeName}'); do
  k get node "$n" -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}{"\n"}'; done | sort -u | xargs)"
if [[ "$(wc -w <<<"$ZONES")" -ge 2 ]]; then pass "$(printf '%-26s %s' "spread across zones" "$ZONES")"
else fail "all Pods in one zone: ${ZONES:-none}"; fi

echo; echo "Traffic (starting a test client)"
if start_client; then
  BODY="$(in_client "$SEND http://$APP/v1/transactions")"
  check "transaction result" "APPROVED" "$(jq -r .status <<<"$BODY" 2>/dev/null)"
  echo "  $BODY"

  echo; echo "Rolling restart under traffic"
  OLD="$(k get pods -l "app.kubernetes.io/name=$APP" -o name | sort)"
  # Runs in the background inside the Pod, so a dropped kubectl connection cannot stop it.
  in_client "rm -f /tmp/stop /tmp/codes; (while [ ! -f /tmp/stop ]; do
    $SEND -o /dev/null -w '%{http_code}\n' http://$APP/v1/transactions >> /tmp/codes; done) </dev/null >/dev/null 2>&1 &"
  sleep 5
  k rollout restart "deploy/$APP" >/dev/null
  if k rollout status "deploy/$APP" --timeout=900s >/dev/null 2>&1; then
    sleep 45   # keep sending while the last old Pod drains
    KEPT="$(comm -12 <(echo "$OLD") <(k get pods -l "app.kubernetes.io/name=$APP" -o name | sort) | wc -l | tr -d ' ')"
    check "old Pods still running" "0" "$KEPT"
  else
    fail "rollout did not finish"
  fi
  in_client "touch /tmp/stop"; sleep 6   # let the last request finish
  TOTAL="$(in_client "wc -l < /tmp/codes" | tr -d ' ')"
  BAD="$(in_client "grep -vc '^200$' /tmp/codes")"
  if [[ "${TOTAL:-0}" -gt 100 && "$BAD" == "0" ]]; then pass "$TOTAL requests sent, 0 failed"
  else fail "${TOTAL:-0} requests sent, ${BAD:-unknown} failed: $(in_client "sort /tmp/codes | uniq -c" | xargs)"; fi
else
  fail "traffic not tested"; fail "rollout not tested"; fail "failed requests not counted"
fi

echo; echo "Terraform"
terraform -chdir="$TF_DIR" plan -input=false -lock=false -detailed-exitcode >/dev/null 2>&1
check "plan exit code (no drift)" "0" "$?"

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
