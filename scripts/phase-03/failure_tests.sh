#!/usr/bin/env bash
# Phase 03: negative tests. T3 deploys a broken image on purpose and rolls it back.
# Usage: ./scripts/phase-03/failure_tests.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-03/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
BROKEN=0
cleanup() {
  stop_client
  if [[ $BROKEN -eq 1 ]]; then k rollout undo "deploy/$APP" >/dev/null 2>&1; fi
}
trap cleanup EXIT

echo "Phase 03 failure tests against $APP"
start_client || { echo "Result: 0 passed, 3 failed"; exit 1; }
CODE="-o /dev/null -w '%{http_code}'"

echo; echo "T1: request with the wrong API key"
check "HTTP status" "401" "$(in_client "KEY=wrong; $SEND $CODE http://$APP/v1/transactions")"

echo; echo "T2: skip the gateway and call the engine directly"
# The same Pod must reach the engine through the gateway, or a dead engine would pass this test.
VIA="$(in_client "$SEND $CODE http://$APP/v1/transactions")"
DIRECT="$(in_client "$SEND $CODE http://transaction-engine/v1/transactions; echo \" \$?\"")"
if [[ "$VIA" == "200" && "$DIRECT" == "000 28" ]]; then pass "through the gateway: HTTP 200, direct: blocked (timed out)"
else fail "through the gateway: HTTP ${VIA:-none}, direct (status, curl exit): ${DIRECT:-none}"; fi

echo; echo "T3: roll out an image that does not exist"
IMAGE="$(k get deploy "$APP" -o jsonpath='{.spec.template.spec.containers[0].image}')"
BROKEN=1
k set image "deploy/$APP" "gateway=${IMAGE%:*}:broken" >/dev/null
START=$SECONDS; WHY=""
while (( SECONDS - START < 480 )) && [[ -z "$WHY" ]]; do
  WHY="$(k get pods -l "app.kubernetes.io/name=$APP" \
    -o jsonpath='{.items[*].status.containerStatuses[*].state.waiting.reason}' | grep -oE 'ErrImagePull|ImagePullBackOff' | head -1)"
  [[ -z "$WHY" ]] && sleep 5
done
READY="$(k get deploy "$APP" -o jsonpath='{.status.availableReplicas}')"
STILL="$(in_client "$SEND $CODE http://$APP/v1/transactions")"
if [[ -n "$WHY" && "$READY" == "3" && "$STILL" == "200" ]]; then pass "new Pod: $WHY, old Pods available: $READY, gateway: HTTP $STILL"
else fail "new Pod: ${WHY:-no pull error seen}, available: ${READY:-0}, gateway: HTTP ${STILL:-none}"; fi
if k rollout undo "deploy/$APP" >/dev/null && k rollout status "deploy/$APP" --timeout=300s >/dev/null 2>&1; then
  BROKEN=0; echo "         rolled back to ${IMAGE##*/}"
else
  echo "         rollback did not finish, run: kubectl -n $NS rollout undo deploy/$APP"
fi

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
