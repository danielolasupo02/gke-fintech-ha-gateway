#!/usr/bin/env bash
# Phase 06: check the budgets, then replace every gateway Pod by eviction, the way a node
# upgrade does, while sending traffic.
# Usage: ./scripts/phase-06/verify_pdb.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-06/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
trap stop_client EXIT

echo "Phase 06 verification for project: $PROJECT_ID"
echo "Run at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo; echo "Budgets"
for name in "$APP" transaction-engine; do
  wait_for_budget "$name"
  check "$name" "max 1 down, 1 allowed now" \
    "max $(k get pdb "$name" -o jsonpath='{.spec.maxUnavailable}') down, $(pdb_status "$name" disruptionsAllowed) allowed now"
done
check "gateway Pods covered" "$(k get deploy "$APP" -o jsonpath='{.status.availableReplicas}')" "$(pdb_status "$APP" expectedPods)"

echo; echo "Maintenance under traffic (starting a test client)"
if ! start_client; then
  fail "not tested, no client"; echo; echo "Result: $PASS passed, $FAILED failed"; exit 1
fi
in_client "rm -f /tmp/stop /tmp/codes; (while [ ! -f /tmp/stop ]; do
  $SEND -o /dev/null -w '%{http_code}\n' http://$APP/v1/transactions >> /tmp/codes; done) </dev/null >/dev/null 2>&1 &"
sleep 5

OLD="$(pods "$APP" | sort)"; REFUSED=0; BREACHES=0; LOWEST=99; START=$SECONDS
sample() {
  local s now want
  s="$(k get pdb "$APP" -o json | jq -r '"\(.status.currentHealthy) \(.status.desiredHealthy)"')"
  now="${s% *}"; want="${s#* }"
  [[ "$now" =~ ^[0-9]+$ ]] || return
  (( now < LOWEST )) && LOWEST=$now
  (( now < want )) && BREACHES=$((BREACHES+1))
}
for pod in $OLD; do
  TRIES=0
  while (( SECONDS - START < 1500 )); do
    if OUT="$(evict "$pod")"; then
      printf '  %3dm%02ds  evicted %s, after %s refusals\n' $(((SECONDS-START)/60)) $(((SECONDS-START)%60)) "$pod" "$TRIES"
      break
    fi
    grep -q "disruption budget" <<<"$OUT" || { echo "  unexpected: $(head -1 <<<"$OUT" | cut -c1-150)"; break; }
    TRIES=$((TRIES+1)); REFUSED=$((REFUSED+1)); sample; sleep 5
  done
  sample
done
wait_for_budget "$APP"
sleep 45   # keep sending while the last evicted Pod drains
in_client "touch /tmp/stop"; sleep 6

KEPT="$(comm -12 <(echo "$OLD") <(pods "$APP" | sort) | grep -c .)"
check "original Pods left" "0" "$KEPT"
if (( REFUSED > 0 )); then pass "$(printf '%-26s %s times' "budget made it wait" "$REFUSED")"
else fail "the budget never refused an eviction"; fi
if (( BREACHES == 0 && LOWEST < 99 )); then pass "$(printf '%-26s %s, never below the budget' "fewest healthy Pods" "$LOWEST")"
else fail "$(printf '%-26s %s, below the budget %s times' "fewest healthy Pods" "$LOWEST" "$BREACHES")"; fi
TOTAL="$(in_client "wc -l < /tmp/codes" | tr -d ' ')"
BAD="$(in_client "grep -vc '^200$' /tmp/codes")"
if [[ "${TOTAL:-0}" -gt 100 && "$BAD" == "0" ]]; then pass "$TOTAL requests sent, 0 failed"
else fail "${TOTAL:-0} requests sent, ${BAD:-unknown} failed: $(in_client "sort /tmp/codes | uniq -c" | xargs)"; fi

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
