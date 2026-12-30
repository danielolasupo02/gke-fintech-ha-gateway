#!/usr/bin/env bash
# Phase 04: negative tests. T2 and T3 change the live replica count and leave it to the
# autoscaler to put right.
# Usage: ./scripts/phase-04/failure_tests.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-04/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

echo "Phase 04 failure tests against the $APP autoscaler"

echo; echo "T1: minimum higher than maximum"
OUT="$(k patch hpa "$APP" --dry-run=server -p '{"spec":{"minReplicas":20}}' 2>&1)"; RC=$?
if [[ $RC -ne 0 ]] && grep -q "maxReplicas" <<<"$OUT"; then pass "refused: $(grep -o 'spec.maxReplicas.*' <<<"$OUT" | head -1 | cut -c1-130)"
else fail "rc=$RC: $(head -1 <<<"$OUT" | cut -c1-150)"; fi

echo; echo "T2: a deploy during a scale-out must not reset the Pod count"
k scale "deploy/$APP" --replicas=5 >/dev/null
k apply -k "$REPO_ROOT/k8s/base" >/dev/null 2>&1
check "replicas after apply" "5" "$(replicas)"

echo; echo "T3: someone scales the gateway down to 1 by hand"
k scale "deploy/$APP" --replicas=1 >/dev/null
START=$SECONDS; NOW=1
while (( SECONDS - START < 180 )); do
  NOW="$(replicas)"; [[ "$NOW" -ge 3 ]] && break
  sleep 3
done
if [[ "$NOW" -ge 3 ]]; then pass "autoscaler restored it to $NOW after $((SECONDS - START))s"
else fail "still $NOW after $((SECONDS - START))s"; fi
k rollout status "deploy/$APP" --timeout=600s >/dev/null 2>&1

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
