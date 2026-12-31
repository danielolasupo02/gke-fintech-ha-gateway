#!/usr/bin/env bash
# Phase 06: try to take too many Pods at once. Only one eviction may succeed each time.
# Usage: ./scripts/phase-06/failure_tests.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-06/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

evict_all() {  # evict_all <app>
  local name="$1" list total accepted=0 refused=0 other="" out pod
  wait_for_budget "$name" || { fail "$name was not healthy to begin with"; return; }
  list="$(pods "$name")"; total="$(grep -c . <<<"$list")"
  for pod in $list; do
    if out="$(evict "$pod")"; then accepted=$((accepted+1))
    elif grep -q "disruption budget" <<<"$out"; then refused=$((refused+1))
    else other="$(head -1 <<<"$out" | cut -c1-150)"; fi
  done
  if (( total > 1 && accepted == 1 && refused == total - 1 )); then
    pass "$total evictions sent: 1 allowed, $refused refused by the budget"
  else fail "$total sent: $accepted allowed, $refused refused by the budget ${other:+, other: $other}"; fi
  sleep 5
  if wait_for_budget "$name"; then echo "         back to $(pdb_status "$name" currentHealthy) healthy Pods"
  else echo "         not back to full strength after 10 minutes"; fi
}

echo "Phase 06 failure tests"
echo; echo "T1: evict every gateway Pod at once"
evict_all "$APP"
echo; echo "T2: evict every engine Pod at once"
evict_all transaction-engine

echo; echo "T3: a budget with two conflicting limits"
OUT="$(k apply --dry-run=server -f - 2>&1 <<<'{"apiVersion":"policy/v1","kind":"PodDisruptionBudget",
  "metadata":{"name":"bad-budget"},"spec":{"minAvailable":2,"maxUnavailable":1,
  "selector":{"matchLabels":{"app":"none"}}}}')"; RC=$?
if [[ $RC -ne 0 ]] && grep -q "cannot be both set" <<<"$OUT"; then pass "refused: minAvailable and maxUnavailable cannot be both set"
else fail "rc=$RC: $(head -1 <<<"$OUT" | cut -c1-150)"; fi

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
