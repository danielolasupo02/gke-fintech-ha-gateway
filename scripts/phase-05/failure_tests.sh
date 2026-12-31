#!/usr/bin/env bash
# Phase 05: attack your own endpoint and expect refusals. Sends up to 1,500 requests.
# Afterwards your IP stays rate limited for about a minute.
# Usage: ./scripts/phase-05/failure_tests.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-05/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
make_headers; trap 'rm -f "$HEADERS"' EXIT
URL="https://$(domain)/v1/transactions"
send() { status -X POST -H "@$HEADERS" "$@"; }

echo "Phase 05 failure tests against $URL"
# Control: a clean request must succeed, or the refusals below would prove nothing.
CLEAN="$(send -d "$TX" "$URL")"
echo "  clean request: HTTP $CLEAN"
[[ "$CLEAN" == "200" ]] || { echo "  stopping: expected 200 (429 means wait a minute and rerun)"; exit 1; }

echo; echo "T1: SQL injection in the query string"
check "HTTP status" "403" "$(send -d "$TX" "$URL?id=1%27%20OR%20%271%27%3D%271%27%20--%20")"

echo; echo "T2: script injection in the JSON body"
check "HTTP status" "403" "$(send -d '{"amount":1,"currency":"<script>alert(1)</script>"}' "$URL")"

echo; echo "T3: request without an API key"
check "HTTP status" "401" "$(status -X POST -H 'Content-Type: application/json' -d "$TX" "$URL")"

echo; echo "T4: flood from one client (limit is 100 a minute)"
CODES="$(mktemp)"; LIMITED=0
for _ in 1 2 3 4 5; do
  seq 300 | xargs -P 30 -I{} curl -s -m 15 -o /dev/null -w '%{http_code}\n' -X POST -H "@$HEADERS" -d "$TX" "$URL" >> "$CODES"
  LIMITED="$(grep -c '^429$' "$CODES")"
  (( LIMITED > 0 )) && break
done
OK="$(grep -c '^200$' "$CODES")"
if (( LIMITED > 0 && OK > 0 )); then pass "$(printf '%s sent: %s allowed, %s refused with HTTP 429' "$(wc -l < "$CODES")" "$OK" "$LIMITED")"
else fail "no rate limiting seen: $(sort "$CODES" | uniq -c | xargs)"; fi
rm -f "$CODES"

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
