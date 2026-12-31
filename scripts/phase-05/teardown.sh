#!/usr/bin/env bash
# Phase 05: destroy everything Terraform manages. The project, its APIs and the secret stay.
# Usage: ./scripts/phase-05/teardown.sh --yes-destroy <project-id>
set -euo pipefail

TF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../terraform/phase-05" && pwd)"
[[ "${1:-}" == "--yes-destroy" && -n "${2:-}" ]] || { sed -n '2,3p' "$0" | sed 's/^# //'; exit 1; }
CURRENT="$(terraform -chdir="$TF_DIR" output -raw project_id)"
[[ "$2" == "$CURRENT" ]] || { echo "Refusing: $2 does not match Terraform project $CURRENT"; exit 1; }

echo "Destroying everything in $2 in 10 seconds. Ctrl+C to abort."
sleep 10
# GKE created the load balancer, not Terraform. If the cluster goes first, the load balancer is
# orphaned: it keeps billing and blocks deletion of the VPC, IP and Cloud Armor policy.
K=(kubectl "--context=gke_${2}_us-central1_fintech-gateway-cluster" -n fintech-gateway)
"${K[@]}" delete ingress transaction-gateway --ignore-not-found --timeout=600s
"${K[@]}" delete managedcertificate,service transaction-gateway --ignore-not-found
echo "Waiting 2 minutes for the load balancer to be removed"
sleep 120
# Deletion protection is read from state, so it has to be applied as false before the destroy.
terraform -chdir="$TF_DIR" apply -input=false -auto-approve -var deletion_protection=false
terraform -chdir="$TF_DIR" destroy -input=false -auto-approve -var deletion_protection=false
