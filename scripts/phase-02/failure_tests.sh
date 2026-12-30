#!/usr/bin/env bash
# Phase 02: negative tests. Each one passes only if the request is refused for the expected reason.
# Usage: ./scripts/phase-02/failure_tests.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-02/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
trap 'stop_pod secret-intruder; stop_pod secret-reader' EXIT

echo "Phase 02 failure tests against secret $SECRET (allow a few minutes)"
start_pod secret-intruder default
start_pod secret-reader transaction-gateway

echo; echo "T1: same namespace, different service account"
REASON=""; START=$SECONDS
while (( SECONDS - START < 480 )) && [[ -z "$REASON" ]]; do
  REASON="$(k get events --field-selector involvedObject.name=secret-intruder,reason=FailedMount \
    -o jsonpath='{range .items[*]}{.message}{"\n"}{end}' 2>/dev/null \
    | grep -ioE "PermissionDenied.*|permission '?secretmanager.*" | head -1 | cut -c1-150)"
  [[ -z "$REASON" ]] && sleep 10
done
PHASE="$(k get pod secret-intruder -o jsonpath='{.status.phase}' 2>/dev/null)"
if [[ -n "$REASON" && "$PHASE" == "Pending" ]]; then pass "Pod never started: $REASON"
else
  fail "phase=${PHASE:-none}, no permission error seen. Last events:"
  k get events --field-selector involvedObject.name=secret-intruder | tail -3 | cut -c1-300
fi

if k wait pod/secret-reader --for=condition=Ready --timeout=600s >/dev/null 2>&1; then
  echo; echo "T2: gateway identity lists every secret in the project"
  # shellcheck disable=SC2016  # expanded inside the Pod, not here
  CODE="$(k exec secret-reader -- bash -c '
    T=$(curl -s -H "Metadata-Flavor: Google" http://169.254.169.254/computeMetadata/v1/instance/service-accounts/default/token \
        | sed "s/.*\"access_token\":\"\([^\"]*\)\".*/\1/")
    curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $T" \
      "https://secretmanager.googleapis.com/v1/projects/$0/secrets"' "$PROJECT_ID" 2>/dev/null)"
  if [[ "$CODE" == "403" ]]; then pass "refused: HTTP 403"; else fail "expected HTTP 403, got ${CODE:-nothing}"; fi

  echo; echo "T3: container overwrites its own secret file"
  OUT="$(k exec secret-reader -- bash -c 'echo tampered > /var/secrets/api-key' 2>&1)"
  if grep -qi "read-only file system" <<<"$OUT"; then pass "refused: Read-only file system"
  else fail "unexpected: $(head -1 <<<"$OUT" | cut -c1-150)"; fi
else
  echo; fail "T2 not run, the reader Pod did not start"; fail "T3 not run, the reader Pod did not start"
fi

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
