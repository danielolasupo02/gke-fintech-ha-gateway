# Phase 4: Horizontal Pod Autoscaling

## Objective
Scale the gateway on CPU at a 60% target, and show that a traffic spike is absorbed
within the service level objectives, then scaled back to save cost.

## What Was Built
- `HorizontalPodAutoscaler` for the gateway, 3 to 10 Pods at 60% CPU
- Load generator in Go that holds a fixed request rate
- Script that moves the Pod count from the manifest to the autoscaler without an outage
- 8 checks, including a live traffic spike, and 3 negative tests

## Configuration

| Item | Value |
|---|---|
| CPU target | 60% of the `250m` request |
| Minimum / maximum | 3 / 10 Pods |
| Scale out | Immediately, at most double every 30 seconds |
| Scale in | After 3 quiet minutes, at most half per minute |
| Load pattern | 50, then 1,500, then 50 requests a second |
| Rated capacity | About 1,500 requests a second at 10 Pods |
| Objectives | 99.9% success, p95 under 250ms |

**Why 60%?** New Pods may have to wait for a new node. The spare 40% carries the spike
until they are ready.

**Why a fixed request rate?** Many load tools slow down when the service does, which hides
the problem. This one keeps sending and counts what it could not send.

## Build

```bash
./scripts/phase-04/build_loadgen.sh "$PROJECT_ID"
./scripts/phase-04/handover_replicas.sh "$PROJECT_ID"
```

## Verification

| Check | Result |
|---|---|
| `verify_autoscaling.sh` | `8 passed, 0 failed` |
| Spike | Scaled out from 3 Pods, then back to 3 |
| Service level objectives | Success rate and p95 within target |
| `failure_tests.sh` | `3 passed, 0 failed` |

### Screenshots

**Autoscaler attached to the gateway**
![Autoscaler configuration](../screenshots/13-hpa-configuration.png)

**CPU and Pod count during the spike**
![Spike in Cloud Monitoring](../screenshots/14-scaling-under-load.png)

**Scaling timeline and objectives**
![Verification passes](../screenshots/15-verify-autoscaling-pass.png)

**Bad limits, redeploy and manual scale-down handled**
![Failure tests pass](../screenshots/16-hpa-failure-tests-pass.png)

## Notes & Issues

### Issue: first load test missed the success target
**Symptom:** At 3,000 requests a second, 99.19% succeeded against a 99.9% target. The
gateway returned no errors and p95 was 66ms, but 9,002 requests could not be sent on time.

**Cause:** Each request used about 1 ms of CPU, so 10 Pods at 60% are sized for roughly
1,500 requests a second. The test ran at twice that.

**Fix:** Set the rated capacity to 1,500 requests a second and tested again.

**Lesson:** Work out capacity from measured cost per request, then set the Pod limit.

## Decisions

1. **No `replicas` in the Deployment.** A fixed value would undo the autoscaler on every
   deploy. Removing it carelessly makes `kubectl apply` drop to 1 Pod, so
   `handover_replicas.sh` updates kubectl's record first.
2. **Minimum of 3, not 1.** Keeps the gateway across zones off-peak.
3. **Maximum of 10.** Caps the bill if traffic is abusive.
4. **CPU as the signal.** Requests per second would need a custom metric.