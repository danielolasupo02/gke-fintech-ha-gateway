# Phase 3: Gateway Deployment

## Objective
Deploy the transaction gateway with explicit resource requests and health probes, and
prove that a rolling update does not drop a single request.

## What Was Built
- Small Go service with two modes: `gateway` (checks the API key, routes) and `engine`
  (simulated transaction engine)
- Private Artifact Registry repository with immutable tags
- 3 gateway Pods across zones and 2 engine Pods
- Network policy that lets only the gateway reach the engine
- 10 checks, including a restart under traffic, and 3 negative tests

## Configuration

| Item | Gateway | Engine |
|---|---|---|
| Replicas | 3 | 2 |
| Requests | `250m` CPU, `256Mi` | `100m` CPU, `128Mi` |
| Readiness | `/readyz` every 5s | `/readyz` every 5s |
| Liveness | `/healthz` every 10s | `/healthz` every 10s |
| Rolling update | `maxUnavailable: 0`, `maxSurge: 1` | Same |

**Why do requests matter more here?** Autopilot bills for what Pods request and sizes
nodes to match. Phase 4 also scales on CPU as a percentage of the request.

**Why two different probes?** Failing readiness only stops traffic. Failing liveness
restarts the container. Neither checks the engine, because an engine outage would then
take every gateway Pod down with it.

**How are requests not dropped?** On shutdown a Pod fails readiness, keeps serving for
20 seconds while traffic moves away, then exits.

## Build

```bash
cd terraform/phase-03 && terraform apply && cd ../..   # 1 to add
./scripts/phase-03/build_push.sh "$PROJECT_ID"
kubectl apply -k k8s/base
```

## Verification

| Check | Result |
|---|---|
| `verify_gateway.sh` | `10 passed, 0 failed` |
| Schema validation | Server-side dry run accepted |
| Rolling restart under traffic | 0 failed requests |
| `failure_tests.sh` | `3 passed, 0 failed` |

### Screenshots

**Three gateway Pods running**
![Gateway workload](../screenshots/09-gateway-deployment.png)

**Private image, version v1**
![Artifact Registry](../screenshots/10-artifact-registry-image.png)

**Zones, live transaction and restart under traffic**
![Verification passes](../screenshots/11-verify-gateway-pass.png)

**Wrong key, bypass attempt and broken release**
![Failure tests pass](../screenshots/12-gateway-failure-tests-pass.png)

## Notes & Issues
<!-- Add real issues here: Symptom, Cause, Fix, Lesson. Delete this section if there were none. -->

## Decisions

1. **Own gateway instead of NGINX.** It rereads the key from the mounted file, so the
   Phase 2 rotation applies without a restart.
2. **Memory limit, no CPU limit.** A CPU limit would throttle bursts.
3. **At least two zones, not three.** Requiring three could block replacement Pods during
   a zone outage.
4. **Minimal image.** No shell or package manager, non-root, read-only filesystem.
