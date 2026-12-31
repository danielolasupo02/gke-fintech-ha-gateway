#!/usr/bin/env bash
# Phase 05: wait until the certificate is active and HTTPS answers. Safe to stop and rerun.
# Usage: ./scripts/phase-05/wait_for_https.sh [project-id]
set -uo pipefail
# shellcheck source=scripts/phase-05/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
D="$(domain)"
echo "Waiting for https://$D (certificates can take up to an hour)"
START=$SECONDS
while (( SECONDS - START < 5400 )); do
  IP="$(k get ingress "$APP" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)"
  CERT="$(cert_status)"
  DOM="$(k get managedcertificate "$APP" -o jsonpath='{.status.domainStatus[0].status}' 2>/dev/null)"
  CODE="$(status -X POST "https://$D/v1/transactions")"
  printf '  %3dm  load balancer: %-15s  certificate: %-12s  domain: %-16s  https: %s\n' \
    $(((SECONDS - START) / 60)) "${IP:-pending}" "${CERT:-pending}" "${DOM:-pending}" "$CODE"
  # 401 is the goal: the gateway answered, and refused a request with no API key.
  [[ "$CERT" == "Active" && "$CODE" == "401" ]] && { echo "Ready"; exit 0; }
  sleep 60
done
echo "Not ready after 90 minutes. Recent events:"
k get events --field-selector "involvedObject.name=$APP" | tail -5 | cut -c1-250
exit 1
