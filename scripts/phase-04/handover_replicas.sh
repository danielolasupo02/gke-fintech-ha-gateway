#!/usr/bin/env bash
# Phase 04: hand the replica count from the manifest to the autoscaler, then apply everything.
#
# Removing "replicas" from a manifest that was applied before makes kubectl reset the live
# Deployment to 1 Pod. Dropping it from kubectl's record of the last apply first avoids that.
# Safe to run more than once.
# Usage: ./scripts/phase-04/handover_replicas.sh [project-id]
set -euo pipefail
# shellcheck source=scripts/phase-04/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BEFORE="$(replicas)"
if [[ "$BEFORE" -lt 3 ]]; then
  echo "Deployment has $BEFORE replicas (paused?), scaling to 3. An HPA ignores a Deployment at 0."
  k scale "deploy/$APP" --replicas=3 >/dev/null
  BEFORE=3
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
k apply view-last-applied "deploy/$APP" -o json | jq 'del(.spec.replicas)' > "$TMP/deploy.json"
k apply set-last-applied -f "$TMP/deploy.json" >/dev/null
k apply -k "$REPO_ROOT/k8s/base"

AFTER="$(replicas)"
echo "Replicas before: $BEFORE, after: $AFTER"
[[ "$AFTER" -ge 3 ]] || { echo "Replica count dropped, check the Deployment"; exit 1; }
k rollout status "deploy/$APP" --timeout=600s
