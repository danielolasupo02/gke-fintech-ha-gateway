# GKE Autopilot High-Availability Gateway for Financial Transactions

Every online payment passes through a front door. It has to stay open, cope with sudden traffic spike
and keep attackers out. This project builds that front door for a fictional payments company, then
tests how resilient it is.

**What I built**

- A secure entrance that checks every payment request before letting it through.
- A system that grows when it gets busy. When traffic jumped to 30 times its quiet level, it went
  from three running copies to seven, then back to three.
- Updates and maintenance without downtime. Every copy was replaced while requests kept coming in,
  and none failed.
- Protection against common attacks, and against one visitor sending too many requests.


![GKE Autopilot high-availability gateway architecture](screenshots/gke-autopilot-high-availability-gateway-architecture.PNG)

## What it does

| Area | Implementation |
|---|---|
| Cluster | Regional Autopilot cluster in `us-central1`, regular channel, private nodes, no Cloud NAT, two-role node service account |
| Gateway | Small Go service that checks the API key and routes to the engine. 3 to 10 Pods across at least two zones |
| Secrets | API key in Secret Manager, mounted as a file through Workload Identity, rotated without a restart |
| Autoscaling | CPU target of 60%, rated at about 1,500 requests a second |
| Edge | HTTPS load balancer, Google-managed certificate, TLS 1.2 or newer, HTTP redirected |
| Protection | Cloud Armor path allowlist, SQL injection and XSS rules, 100 requests a minute per client IP |
| Availability | Rolling updates with `maxUnavailable: 0`, disruption budgets with `maxUnavailable: 1`, 20-second drain |
| Infrastructure | Three Terraform modules, tests, and locked remote state in Cloud Storage |

## Results

| Test | Result |
|---|---|
| Traffic spike, 50 to 1,500 requests a second | 3 to 7 Pods and back, 99.98% success, p95 of 6ms |
| Rolling restart under traffic | 2,990 requests, 0 failed |
| Every gateway Pod evicted under traffic | 2,321 requests, 0 failed, never fewer than 2 healthy Pods |
| Secret rotated while a Pod is running | New value visible after 134 seconds, no restart |
| Refactor of the live Terraform into modules | 11 resources moved, 0 added, changed or destroyed |

## Evidence

**Regional Autopilot cluster on the regular channel**

![Cluster overview](screenshots/01-autopilot-cluster-overview.png)

**Unsafe Pods refused by two layers:** Autopilot stops privileged containers, and the namespace's
own Pod Security policy stops host namespaces.

![Privileged and host-namespace Pods refused](screenshots/04-failure-tests-pass.png)

**One identity can read the secret, and a rotated key reaches the running Pod.** The checks
compare hashes, so the key itself is never shown.

![Secret mount, leak check and rotation pass](screenshots/07-verify-secrets-pass.png)

**Zero-downtime restart:** every Pod replaced with no failed requests.

![Rolling restart under traffic](screenshots/11-verify-gateway-pass.png)

**Bypass and bad release contained:** a direct call to the engine is blocked, and a broken image
never replaces a working Pod.

![Wrong key, bypass and broken image handled](screenshots/12-gateway-failure-tests-pass.png)

**Traffic spike absorbed within the service level objectives**

![Autoscaling timeline and results](screenshots/15-verify-autoscaling-pass.png)

**Cloud Armor rules in front of the gateway**

![Cloud Armor policy rules](screenshots/18-cloud-armor-policy.png)

**Attacks from the internet refused:** SQL injection, script injection, a missing API key, and a
flood in which 188 of 300 requests were answered with HTTP 429.

![Attack tests pass](screenshots/20-attack-tests-pass.png)

**Maintenance under traffic:** the disruption budget made evictions wait 13 times while each Pod
was replaced.

![Every Pod evicted with no failed requests](screenshots/22-verify-pdb-pass.png)

**Flat Terraform moved into modules on the live cluster**

![Refactor plan with nothing destroyed](screenshots/25-refactor-plan.png)

**State locking, private state, input validation and drift repair**

![Terraform failure tests pass](screenshots/27-terraform-failure-tests-pass.png)

## What the tests found

- **Autopilot accepted host namespaces.** Google's documentation says it blocks `hostNetwork` and
  host namespaces, but this cluster admitted Pods using both. The gateway namespace now enforces
  the `restricted` Pod Security Standard. [Phase 1](docs/01-autopilot-cluster.md)
- **The first load test missed its target.** At 3,000 requests a second the gateway returned no
  errors, but 0.8% of requests could not be sent on time. Measured CPU per request put the real
  capacity of 10 Pods near 1,500 a second. [Phase 4](docs/04-horizontal-autoscaling.md)

## Phases

Each phase has its own write-up with configuration, verification results and decisions.

| # | Phase | Doc |
|---|---|---|
| 1 | Autopilot cluster, VPC and node identity | [01](docs/01-autopilot-cluster.md) |
| 2 | Secret Manager CSI and live rotation | [02](docs/02-secret-management.md) |
| 3 | Gateway deployment, probes and rollouts | [03](docs/03-gateway-deployment.md) |
| 4 | Horizontal Pod autoscaling and load test | [04](docs/04-horizontal-autoscaling.md) |
| 5 | HTTPS ingress and Cloud Armor | [05](docs/05-ingress-cloud-armor.md) |
| 6 | Pod disruption budgets | [06](docs/06-pod-disruption-budgets.md) |
| 7 | Terraform modules and remote state | [07](docs/07-terraform-modules.md) |

Every phase has a `verify_*.sh` script that checks the live deployment and a `failure_tests.sh`
that passes only when unsafe requests are refused for the right reason.

## Repository layout

```
terraform/phase-07               Final configuration: three modules, tests, remote state
terraform/phase-01 ... phase-05  Earlier snapshots, kept as history (phases 4 and 6 needed none)
k8s/base                         Kubernetes manifests, applied with Kustomize
app                              Gateway and simulated engine in Go, with unit tests
tools/loadgen                    Fixed-rate load generator
scripts/phase-01 ... phase-07    Setup, verification and failure tests
docs                             One write-up per phase
screenshots                      Evidence, numbered 01 to 27, plus the architecture diagram
```

## Quick start

Needs `gcloud`, `kubectl`, `jq` and Terraform 1.7 or newer. Cloud Shell works.

```bash
# 1. Project, APIs and secret
./scripts/phase-01/create-project.sh
export PROJECT_ID=your-project-id        # printed by the script above
./scripts/phase-01/setup_env.sh "$PROJECT_ID"
./scripts/phase-02/create-secret.sh "$PROJECT_ID"

# 2. Infrastructure
gcloud storage buckets create "gs://$PROJECT_ID-tfstate" --project="$PROJECT_ID" \
  --location=us-central1 --uniform-bucket-level-access --public-access-prevention
echo "project_id = \"$PROJECT_ID\"" > terraform/phase-07/terraform.tfvars
terraform -chdir=terraform/phase-07 init -backend-config="bucket=$PROJECT_ID-tfstate"
terraform -chdir=terraform/phase-07 apply

# 3. Image and manifests
sed -i "s/fintech-gateway-2933/$PROJECT_ID/g" k8s/base/*.yaml
gcloud builds submit app \
  --tag "us-central1-docker.pkg.dev/$PROJECT_ID/gateway/transaction-gateway:v1"
./scripts/phase-05/set_domain.sh "$PROJECT_ID"
kubectl apply -k k8s/base

# 4. Wait for the certificate, then test
./scripts/phase-05/wait_for_https.sh "$PROJECT_ID"
./scripts/phase-05/failure_tests.sh "$PROJECT_ID"
./scripts/phase-06/verify_pdb.sh "$PROJECT_ID"
```

## Key decisions

- **Terraform instead of `gcloud create-auto`.** Changes are reviewed as a plan, and drift shows up.
- **Secret value kept out of Terraform.** gcloud creates it, so it never reaches the state file.
- **Readiness ignores the engine.** Otherwise an engine outage would take every gateway Pod down too.
- **No `replicas` in the Deployment.** A fixed count would undo the autoscaler on every deploy.
- **One ingress backend, no path rules.** Unmatched paths would skip the Cloud Armor policy.
- **At most 1 Pod down, not at least 2 up.** At 10 Pods, a minimum of 2 would allow losing 8.
- **`moved` blocks for the refactor.** Without them, Terraform planned to rebuild the cluster.

## Cost

The load balancer, Cloud Armor and running Pods are billed around the clock, so the lab is meant
to be torn down after use. A $20 Cloud Billing budget alerts at 50%, 90% and 100%.

## Teardown

```bash
./scripts/phase-07/teardown.sh --yes-destroy "$PROJECT_ID"
```

Removes the load balancer first, because GKE created it and Terraform does not know about it. The
secret and the state bucket remain. Deleting the project removes everything.