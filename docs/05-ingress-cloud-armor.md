# Phase 5: HTTPS Ingress and Cloud Armor

## Objective
Expose the gateway to the internet over HTTPS only, behind a web application firewall and
a rate limit, and prove that attacks are refused before they reach a Pod.

## What Was Built
- External Application Load Balancer from a GKE Ingress, on a reserved static IP
- Google-managed certificate, HTTP to HTTPS redirect, TLS 1.2 or newer
- Cloud Armor policy with an allowlisted path, WAF rules and a rate limit per client
- `BackendConfig` with health checks and connection draining matched to the gateway
- 8 checks from outside the cluster and 4 attack tests

## Configuration

| Priority | Cloud Armor rule | Answer |
|---|---|---|
| 1000 | Path outside `/v1/` | 404 |
| 1100 | SQL injection (OWASP CRS 4.22) | 403 |
| 1200 | Cross-site scripting (OWASP CRS 4.22) | 403 |
| 2000 | Over 100 requests a minute from one IP | 429 |
| Default | Anything else | 403 |

| Item | Value |
|---|---|
| Backend type | Container-native, straight to Pod IPs |
| Health check | `/readyz` on 8080 every 5 seconds |
| Connection draining | 20 seconds, same as the gateway |

**How is a request handled?** TLS ends at the load balancer. Cloud Armor checks the path,
the content and the rate. The gateway then checks the API key, and only then does the
transaction engine see anything.

**Why one default backend and no path rules?** Requests that match no path rule go to a
GKE backend with no Cloud Armor policy. A single backend leaves no way around it.

## Build

```bash
cd terraform/phase-05 && terraform apply && cd ../..   # 3 to add
./scripts/phase-05/set_domain.sh "$PROJECT_ID"
kubectl apply -k k8s/base
./scripts/phase-05/wait_for_https.sh "$PROJECT_ID"
```

## Verification

| Check | Result |
|---|---|
| `verify_edge.sh` | `8 passed, 0 failed` |
| Transaction over HTTPS | `APPROVED` |
| `failure_tests.sh` | `4 passed, 0 failed` |

### Screenshots

**Ingress with certificate and healthy backend**
![Ingress details](../screenshots/17-ingress-load-balancer.png)

**Cloud Armor rules**
![Cloud Armor policy](../screenshots/18-cloud-armor-policy.png)

**Public endpoint checks**
![Verification passes](../screenshots/19-verify-edge-pass.png)

**Injection, missing key and flood refused**
![Attack tests pass](../screenshots/20-attack-tests-pass.png)

## Notes & Issues
<!-- Add real issues here: Symptom, Cause, Fix, Lesson. Delete this section if there were none. -->

## Decisions

1. **Free wildcard DNS (sslip.io).** The lab has no domain of its own. Production would
   use a domain the company controls.
2. **WAF at sensitivity 1.** Fewest false positives. Raise it after reviewing logs.
3. **Rate limit per IP.** Simple, but customers behind one shared IP also share the limit.
