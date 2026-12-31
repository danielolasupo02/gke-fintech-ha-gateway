#!/usr/bin/env bash
# Phase 06: eviction helpers, on top of the Phase 03 helpers and test client.
# shellcheck source=scripts/phase-03/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../phase-03/common.sh"

pods()       { k get pods -l "app.kubernetes.io/name=$1" --field-selector=status.phase=Running \
                 -o json | jq -r '.items[] | select(.metadata.deletionTimestamp == null) | .metadata.name'; }
pdb_status() { k get pdb "$1" -o jsonpath="{.status.$2}"; }

# Sends the same request that a node drain sends. The API server answers from the budget.
evict() {
  kubectl --context="gke_${PROJECT_ID}_${REGION}_${CLUSTER}" create \
    --raw "/api/v1/namespaces/$NS/pods/$1/eviction" -f - 2>&1 \
    <<<"{\"apiVersion\":\"policy/v1\",\"kind\":\"Eviction\",\"metadata\":{\"name\":\"$1\",\"namespace\":\"$NS\"}}"
}

wait_for_budget() {  # wait until every Pod is healthy and one disruption is allowed again
  local start=$SECONDS
  while (( SECONDS - start < 600 )); do
    [[ "$(pdb_status "$1" disruptionsAllowed)" == "1" && \
       "$(pdb_status "$1" currentHealthy)" == "$(pdb_status "$1" expectedPods)" ]] && return 0
    sleep 5
  done
  return 1
}
