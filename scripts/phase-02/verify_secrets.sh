#!/usr/bin/env bash
# Phase 02: verify the secret end to end, including a live rotation.
# Adds one new secret version per run and removes its test Pod.
# Usage: ./scripts/phase-02/verify_secrets.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-02/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
trap 'stop_pod secret-reader' EXIT

check() {  # check "<description>" "<expected>" "<actual>"
  if [[ "$2" == "$3" ]]; then pass "$(printf '%-26s %s' "$1" "$3")"
  else fail "$(printf '%-26s expected %s, got %s' "$1" "$2" "${3:-<empty>}")"; fi
}

echo "Phase 02 verification for project: $PROJECT_ID"
echo "Run at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo; echo "Add-on"
JSON="$(gcloud container clusters describe "$CLUSTER" --region="$REGION" --project="$PROJECT_ID" --format=json)"
check "secret manager add-on" "true" "$(jq -r '.secretManagerConfig.enabled' <<<"$JSON")"
check "automatic rotation"    "true" "$(jq -r '.secretManagerConfig.rotationConfig.enabled' <<<"$JSON")"

echo; echo "Access"
NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
WANT="principal://iam.googleapis.com/projects/$NUMBER/locations/global/workloadIdentityPools/$PROJECT_ID.svc.id.goog/subject/ns/$NS/sa/transaction-gateway"
GOT="$(gcloud secrets get-iam-policy "$SECRET" --project="$PROJECT_ID" --format=json | jq -r '[.bindings[]?.members[]] | join(",")')"
if [[ "$GOT" == "$WANT" ]]; then pass "only identity on the secret  ns/${GOT##*/ns/}"
else fail "identities on the secret: ${GOT:-none}"; fi

echo; echo "Mounted file (a new node can take a few minutes)"
start_pod secret-reader transaction-gateway
if k wait pod/secret-reader --for=condition=Ready --timeout=600s >/dev/null 2>&1; then
  pass "pod mounted the secret"
  BEFORE="$(live_hash)"
  check "file matches (sha256)" "$BEFORE" "$(mount_hash secret-reader)"
else
  fail "pod did not start. Last events:"
  k get events --field-selector involvedObject.name=secret-reader | tail -4 | cut -c1-300
fi
check "Kubernetes Secrets" "0" "$(k get secrets --no-headers 2>/dev/null | wc -l | tr -d ' ')"

echo; echo "Leaks"
VALUE="$(gcloud secrets versions access latest --secret="$SECRET" --project="$PROJECT_ID")"
if [[ -z "$VALUE" ]]; then
  fail "could not read the secret, leak check not run"
elif grep -rqF -f <(printf '%s\n' "$VALUE") "$REPO_ROOT"; then
  fail "the secret value is in the repo folder"
else
  pass "value not in the repo folder, Terraform state included"
fi
unset VALUE

echo; echo "Rotation"
if [[ -n "${BEFORE:-}" ]]; then
  UID_BEFORE="$(k get pod secret-reader -o jsonpath='{.metadata.uid}')"
  "$PHASE_DIR/create-secret.sh" "$PROJECT_ID" --rotate >/dev/null 2>&1
  AFTER="$(live_hash)"
  echo "  new version added: $BEFORE -> $AFTER, waiting for the Pod to see it"
  START=$SECONDS; SEEN=""
  while (( SECONDS - START < 480 )); do
    SEEN="$(mount_hash secret-reader)"
    [[ "$SEEN" == "$AFTER" && "$AFTER" != "$BEFORE" ]] && break
    sleep 10
  done
  if [[ "$SEEN" == "$AFTER" && "$AFTER" != "$BEFORE" ]]; then
    pass "file updated after $((SECONDS - START))s  $SEEN"
  else
    fail "file not updated after $((SECONDS - START))s, still ${SEEN:-<empty>}"
  fi
  NOW="$(k get pod secret-reader -o jsonpath='{.metadata.uid}/{.status.containerStatuses[0].restartCount}')"
  check "same Pod, no restart" "$UID_BEFORE/0" "$NOW"
else
  fail "rotation not tested, no running Pod"
  fail "restart not tested, no running Pod"
fi

echo; echo "Terraform"
terraform -chdir="$TF_DIR" plan -input=false -lock=false -detailed-exitcode >/dev/null 2>&1
check "plan exit code (no drift)" "0" "$?"

echo; echo "Result: $PASS passed, $FAILED failed"
[[ $FAILED -eq 0 ]]
