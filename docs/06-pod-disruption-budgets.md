# Phase 6: Pod Disruption Budgets

## Objective
Stop routine maintenance from taking down too many Pods at once, and prove that every
gateway Pod can be replaced under traffic without a failed request.

## What Was Built
- `PodDisruptionBudget` for the gateway and for the transaction engine
- Maintenance test that evicts every gateway Pod in turn while traffic flows
- 7 checks and 3 negative tests

## Configuration

| Item | Value |
|---|---|
| Limit | `maxUnavailable: 1` for both workloads |
| Gateway Pods covered | 3 to 10, following the autoscaler |
| Engine Pods covered | 2 |
| Broken Pods | `unhealthyPodEvictionPolicy: AlwaysAllow` |

**What does a budget protect against?** Voluntary disruptions, such as node upgrades,
which remove Pods through the eviction API. When the budget is used up, the API server
refuses and the drain has to wait.

**What does it not protect against?** Node crashes, `kubectl delete`, and rolling updates.
Zone spreading (Phase 3) and the rolling update settings cover those.

**How long does it hold?** GKE respects a budget for one hour while draining a node, then
evicts anyway. Pods must therefore start quickly. A budget that never allows a disruption
only delays the problem.

## Build

```bash
kubectl apply -k k8s/base
kubectl -n fintech-gateway get pdb
```

## Verification

| Check | Result |
|---|---|
| `verify_pdb.sh` | `7 passed, 0 failed` |
| All original gateway Pods replaced | Never more than 1 down |
| Requests during maintenance | 0 failed |
| `failure_tests.sh` | `3 passed, 0 failed` |

Autopilot manages the nodes, so the tests do not drain them. They send the same eviction
requests that a drain sends.

### Screenshots

**Both budgets, with one disruption allowed**
![Disruption budgets](../screenshots/21-disruption-budgets.png)

**Every gateway Pod replaced under traffic**
![Verification passes](../screenshots/22-verify-pdb-pass.png)

**Mass evictions refused**
![Failure tests pass](../screenshots/23-pdb-failure-tests-pass.png)

## Notes & Issues
<!-- Add real issues here: Symptom, Cause, Fix, Lesson. Delete this section if there were none. -->

## Decisions

1. **`maxUnavailable: 1`, not `minAvailable: 2`.** With 10 Pods during a spike, a minimum
   of 2 would let maintenance remove 8 of them.
2. **A budget for the engine too.** A healthy gateway with no engine still fails every
   transaction.
3. **Broken Pods can always be evicted.** Otherwise one crashing Pod could hold up a
   security upgrade.
