#!/usr/bin/env bash
# Phase 05: write the certificate's domain into k8s/base/ingress.yaml.
# Without a domain, uses sslip.io, a free DNS service where 1-2-3-4.sslip.io resolves to 1.2.3.4.
# With your own domain, create an A record to the printed IP before applying the manifests.
# Usage: ./scripts/phase-05/set_domain.sh <project-id> [domain]
set -euo pipefail
# shellcheck source=scripts/phase-05/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

IP="$(gateway_ip)"
[[ -n "$IP" ]] || { echo "No reserved IP found, apply terraform/phase-05 first"; exit 1; }
DOMAIN="${2:-gateway.${IP//./-}.sslip.io}"
sed -i "/domains:/{n;s/- .*/- $DOMAIN/}" "$INGRESS_FILE"
echo "IP:     $IP"
echo "Domain: $(domain)"

RESOLVED="$(getent ahostsv4 "$DOMAIN" | awk '{print $1; exit}' || true)"
if [[ "$RESOLVED" == "$IP" ]]; then
  echo "DNS:    resolves to the gateway IP"
else
  echo "DNS:    resolves to ${RESOLVED:-nothing}, but must be $IP before the certificate can be issued"
  exit 1
fi
