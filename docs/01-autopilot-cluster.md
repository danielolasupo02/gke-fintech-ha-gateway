# Phase 1: GKE Autopilot Cluster

## Objective
Create a GKE Autopilot cluster for the transaction gateway with private nodes,
Workload Identity and the regular release channel, and prove its security controls
work on the live cluster.

## What Was Built
- Regional Autopilot cluster `fintech-gateway-cluster` in `us-central1`
- Dedicated VPC, private nodes and a two-role node service account
- `fintech-gateway` namespace enforcing the `restricted` Pod Security Standard
- 11 cluster checks and 4 negative tests
- $20 project budget with alerts at 50%, 90% and 100%

## Configuration

| Item | Value |
|---|---|
| Project | `fintech-gateway-2933` |
| GKE version | `1.36.6-gke.1146000`, `REGULAR` channel |
| Workload pool | `fintech-gateway-2933.svc.id.goog` |
| Node / Pod / Service ranges | `10.10.0.0/20`, `10.20.0.0/16`, `10.30.0.0/20` |
| Node identity | `gke-gateway-nodes`: default node role, Artifact Registry reader |

**Why Workload Identity?** Pods get their own Google identity instead of borrowing
the node's. Phase 2 uses it to read one secret, with no key file.

**Why no Cloud NAT?** Private Google Access covers Artifact Registry and Google
APIs. A payment gateway has no reason to reach the open internet.

## Build

```bash
cd terraform/phase-01
terraform init
terraform plan -out=phase01.tfplan   # 17 to add
terraform apply phase01.tfplan
kubectl apply -f ../../k8s/base/namespace.yaml
```

## Verification

| Check | Result |
|---|---|
| `verify_cluster.sh` | `11 passed, 0 failed` |
| Identity seen from inside a Pod | Workload pool, not the node account |
| `failure_tests.sh` | `4 passed, 0 failed` |

### Screenshots

**Cluster running in us-central1 on the regular channel**
![Cluster overview](../screenshots/01-autopilot-cluster-overview.png)

**Workload Identity and node service account**
![Cluster security settings](../screenshots/02-workload-identity-security.png)

**Live cluster checks**
![Verification passes](../screenshots/03-verify-cluster-pass.png)

**Unsafe requests refused**
![Failure tests pass](../screenshots/04-failure-tests-pass.png)

## Notes & Issues

### Issue: Autopilot accepted host namespaces
**Symptom:** A server-side dry run accepted a Pod with `hostNetwork: true`. The same
happened with `hostPID: true`.

**Cause:** Google's documentation says Autopilot blocks both, but admission on this
cluster did not. It did refuse privileged containers and `hostPath`.

**Fix:** Enforced Pod Security Admission on the gateway namespace.

**Lesson:** Test a platform's guardrails before relying on them.

### Issue: setup ran against an old project
**Cause:** `export PROJECT_ID=` failed, so the shell kept an earlier project's value.

**Fix:** Exported the new ID and reran the script.

## Decisions

1. **Terraform instead of `gcloud create-auto`.** It gives a reviewable plan and
   drift detection.
2. **Custom node service account.** The Compute Engine default account can hold
   broad project access.
3. **Public control plane endpoint.** Keeps `kubectl` usable from Cloud Shell.
   Production would restrict it.
4. **Deletion protection on.** `teardown.sh` switches it off deliberately.
