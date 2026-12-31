# ADR 0008: Local fallback for cloud usage

Date: 2026-12-30

Status: accepted. Implemented in `scripts/factory_usage.exs`, `scripts/factory_queue.exs`, and `scripts/factory_deliver.exs`. Off until `fallback` is set.

## Context

A cloud usage limit used to stop all cloud work until the reset. Local Ollama models already run behind Codex on this Mac, so the factory can keep working through that wait.

## Decisions

1. **The controller decides.** `"fallback": "model-name"` in `~/.software-factory/models.json` names one configured local model. Workers never choose it. Without the setting, exhausted work waits for the reset as before. Grok checks usage even then.
2. **One answer per cloud harness.** `FactoryUsage.check/3` returns available, limited until a reset time, or unknown. A harness supplies a reader in `scripts/usage-read.mjs` and reports `usage_limit_exceeded` when a limit cuts off a run. Each harness has its own deferral record.
3. **Check before every cloud run and review.** Work moves when any usage window reaches the cutoff: 90% used for Codex and 80% for [Grok](0009-grok-adapter.md), adjustable under `"cutoffs"`. A missing, incomplete, or stale reading also moves that attempt, so no cloud session starts unchecked. The next attempt reads usage again.
4. **Move straight to the local model.** Issues labeled for a local model stay on it. The controller never edits labels and binds the label the issue carried. If the local model is unavailable, the work waits with a visible reason.
5. **One choice per attempt.** `run.json` records the original harness, the reason, and the reset time. Later attempts return to the cloud after the reset.
6. **An interrupted run restarts clean.** After a confirmed limit, the controller verifies that the worker stopped cleanly, no process or controller lock remains, and nothing was committed or published. It keeps the partial attempt in its own folder, requeues the issue, and pins the next attempt to the local model. Any doubt holds the queue. A failed local attempt also holds the queue.
7. **Reviews follow the same rule.** The local reviewer needs its own passing trial. If a cloud review process exits without a result before any verdict and a fresh reading confirms the limit, the ledger keeps that attempt and its usage and switches once to the local reviewer. Timeouts and all other failures stop the ledger. During [automatic repair](0010-automatic-repair.md), a cloud reviewer out of usage between rounds may use that same single switch. A limit that interrupts a repair worker or a later review ends the loop.

```mermaid
flowchart LR
    Work["Cloud run or review"] --> Usage{"Usage below cutoff?"}
    Usage -->|yes| Cloud["Cloud harness"]
    Usage -->|no or unknown| Local{"Local fallback ready?"}
    Cloud -->|limit hit mid-run| Check{"Stopped and unpublished?"}
    Check -->|no| Hold["Hold for operator"]
    Check -->|yes, once| Local
    Local -->|yes| Run["Local model through Codex"]
    Local -->|no| Wait["Wait"]
```

## Alternatives

| Alternative                       | Reason not chosen                                                                               |
| --------------------------------- | ----------------------------------------------------------------------------------------------- |
| Continue partial edits locally    | The [manual handoff](../LOCAL-HANDOFF.md) needs operator approval and closes the delivery gate. |
| Switch to another cloud harness   | Spends a second subscription and adds a second failure path.                                    |
| Start the cloud run without usage | A limit would interrupt it later, and paid usage could go unnoticed.                            |

## Consequences

- [ADR 0005](0005-harness-adapters.md) decisions 6 and 7 now allow this one automatic switch. Other failures are never retried on another model.
- `FACTORY_SIMULATE_EXHAUSTED=<harness>` marks a harness exhausted for testing. It cannot make a harness available or confirm an interruption.
- Interrupted attempts stay on disk under `queue/runs/`.
