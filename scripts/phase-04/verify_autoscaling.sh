#!/usr/bin/env bash
# Phase 04: check the autoscaler, then drive a traffic spike and record what it does.
# Takes about 17 minutes. Usage: ./scripts/phase-04/verify_autoscaling.sh [project-id] [peak-rate]
set -uo pipefail
# shellcheck source=scripts/phase-04/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
RATE="${2:-3000}"
trap 'k delete job loadtest --ignore-not-found --wait=false >/dev/null 2>&1' EXIT

echo "Phase 04 verification for project: $PROJECT_ID"
echo "Run at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo; echo "Autoscaler"
H="$(k get hpa "$APP" -o json)"
h() { jq -r "$1" <<<"$H"; }
check "target"            "Deployment/$APP" "$(h '.spec.scaleTargetRef | .kind + "/" + .name')"
check "CPU target"        "60"   "$(h '.spec.metrics[0].resource.target.averageUtilization')"
check "min and max Pods"  "3-10" "$(h '"\(.spec.minReplicas)-\(.spec.maxReplicas)"')"
check "reading metrics"   "True" "$(h '.status.conditions[]? | select(.type=="ScalingActive") | .status')"

echo; echo "Traffic spike: 50, then $RATE, then 50 requests a second"
k delete job loadtest --ignore-not-found >/dev/null 2>&1
sed -e "s/__PROJECT__/$PROJECT_ID/" -e "s/__RATE__/$RATE/" "$PHASE_DIR/loadtest-job.yaml.tmpl" | k apply -f - >/dev/null
if ! k wait pod -l job-name=loadtest --for=condition=Ready --timeout=600s >/dev/null 2>&1; then
  echo "  load generator did not start:"
  k get events --sort-by=.lastTimestamp | grep loadtest | tail -3 | cut -c1-250
fi

printf '  %6s  %5s  %7s  %5s\n' "time" "CPU" "wanted" "ready"
START=$SECONDS; PEAK=0; LAST=""
while (( SECONDS - START < 1500 )); do
  read -r CPU WANT < <(k get hpa "$APP" -o json 2>/dev/null \
    | jq -r '"\(.status.currentMetrics[0]?.resource.current.averageUtilization // "-") \(.status.desiredReplicas // 0)"')
  READY="$(available)"; READY="${READY:-0}"
  (( READY > PEAK )) && PEAK=$READY
  # One line per change in Pod count keeps the table short enough for one screenshot.
  if [[ "$WANT/$READY" != "$LAST" ]]; then
    T=$((SECONDS - START)); printf '  %3dm%02ds  %4s%%  %7s  %5s\n' $((T/60)) $((T%60)) "${CPU:--}" "${WANT:--}" "$READY"
    LAST="$WANT/$READY"
  fi
  JOB="$(k get job loadtest -o jsonpath='{.status.succeeded}/{.status.failed}' 2>/dev/null)"
  [[ "$JOB" != "/" && -n "$JOB" ]] && break
  sleep 10
done
END="$(available)"
SUMMARY="$(k logs job/loadtest 2>/dev/null | tail -1)"
s() { jq -r ".$1 // empty" <<<"$SUMMARY" 2>/dev/null; }

echo; echo "Result of the spike"
if (( PEAK > 3 && PEAK <= 10 )); then pass "$(printf '%-26s 3 -> %s Pods' "scaled out" "$PEAK")"
else fail "$(printf '%-26s peak was %s Pods, expected 4 to 10' "scaled out" "$PEAK")"; fi
check "scaled back in" "3" "${END:-0}"
OK="$(s success_pct)"; P95="$(s p95_ms)"
if jq -en --argjson v "${OK:-0}" '$v >= 99.9' >/dev/null; then
  pass "$(printf '%-26s %s%% of %s requests (target 99.9%%)' "success rate" "$OK" "$(s total)")"
else fail "$(printf '%-26s %s%% (target 99.9%%): %s' "success rate" "${OK:-0}" "${SUMMARY:-no summary}")"; fi
if [[ -n "$P95" && "$P95" -lt 250 ]]; then pass "$(printf '%-26s %sms (target under 250ms)' "p95 latency" "$P95")"
else fail "$(printf '%-26s %sms (target under 250ms)' "p95 latency" "${P95:-none}")"; fi

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
