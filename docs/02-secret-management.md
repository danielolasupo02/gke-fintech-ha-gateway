# Phase 2: Secret Management

## Objective
Give the gateway its API key from Google Secret Manager as a mounted file, readable by
one workload identity, with no copy in Git, Terraform state or Kubernetes Secrets.

## What Was Built
- Secret Manager add-on enabled on the cluster, with automatic rotation
- `gateway-api-key` secret, created with gcloud
- `transaction-gateway` Kubernetes service account with access to that one secret
- `SecretProviderClass` that maps the secret to `/var/secrets/api-key`
- 10 checks, including a live rotation, and 3 negative tests

## Configuration

| Item | Value |
|---|---|
| Secret | `gateway-api-key`, automatic replication |
| CSI driver | `secrets-store-gke.csi.k8s.io` (Google managed) |
| Provider | `gke` |
| Version mounted | `latest` |
| Rotation interval | 120 seconds |
| Role | `roles/secretmanager.secretAccessor`, on the secret only |
| Identity | `ns/fintech-gateway/sa/transaction-gateway` |

**Why not a Kubernetes Secret?** It is base64, not encryption, and tends to end up in
Git. Here the repo holds only a reference.

**How does the Pod authenticate?** Through the Phase 1 workload pool. The IAM grant names
the Kubernetes service account directly, so there is no key file and no Google service
account in between.

## Build

```bash
./scripts/phase-02/create-secret.sh "$PROJECT_ID"
cd terraform/phase-02
terraform apply              # 1 to add, 1 to change
kubectl apply -k ../../k8s/base
```

## Verification

| Check | Result |
|---|---|
| `verify_secrets.sh` | `10 passed, 0 failed` |
| Mounted file against Secret Manager | SHA-256 hashes match |
| Rotation | File updated, same Pod, no restart |
| `failure_tests.sh` | `3 passed, 0 failed` |

The scripts compare hashes, so the key never appears in a terminal or screenshot.

### Screenshots

**Secret with its original and rotated versions**
![Secret versions](../screenshots/05-secret-versions.png)

**Only the gateway's identity holds a role on the secret**
![Secret permissions](../screenshots/06-secret-permissions.png)

**Mount, leak check and live rotation**
![Verification passes](../screenshots/07-verify-secrets-pass.png)

**Other identities and actions refused**
![Failure tests pass](../screenshots/08-secret-failure-tests-pass.png)

## Notes & Issues
<!-- Add real issues here: Symptom, Cause, Fix, Lesson. Delete this section if there were none. -->

## Decisions

1. **Secret created with gcloud, access granted by Terraform.** A value managed by
   Terraform would sit in the state file.
2. **`latest` instead of a pinned version.** Rotation reaches running Pods. The trade-off
   is that a bad value does too, so production may pin versions and roll them out.
3. **Access on the secret, not the project.** The gateway cannot list or read any other
   secret. Project owners still can.
4. **API token not mounted.** The gateway never calls the Kubernetes API.
