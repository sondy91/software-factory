# ADR 0012: Durable run/attempt state in a controller-owned file

Date: 2026-12-31

Status: accepted. Implemented in `scripts/factory_run_state.exs`
(`FactoryRunState`), created by `scripts/factory_run.exs`, and read
read-only by the console's `FactoryConsole.RunRoots`.

## Context

AS-80 showed the read-only console's observations come only from
`run.json` plus a worker `report.json`. `run.json` is write-once (worker
continuation binds its bytes), `delivery.json` tracks one delivery tick
at a time, and claims live in a separate directory. There was no single
record that said which attempt a run was on, what the controller last
confirmed externally, or whether an external write had started without a
recorded outcome. Restarting the controller therefore meant inferring
recovery from scattered files. Scope is refined from AS-80 accordingly:
no database, no new service — one versioned file next to `run.json`.

## Decisions

1. **One file, one owner.** `run-state.json` (schema v1) lives in the run
   directory. Only the controller writes it, atomically (temporary file
   in the same directory, fsync, rename, mode `0600`); workers never
   write it and the console only reads it. `run.json` stays write-once.
2. **Run vs. attempt.** The run is identified by `issue_id`, `issue_key`,
   and the recorded `base_sha`. Attempts are append-only and numbered
   monotonically; an attempt whose `base_sha` differs from the run's is
   rejected, never silently adopted. A retry is a new attempt, not a
   rewrite of history.
3. **Lifecycle.** `claimed -> running -> delivering -> review_ready`,
   with `parked`, `failed`, `interrupted`, and `uncertain` as
   non-terminal or terminal holding states. Transitions outside the
   recorded table are rejected. A transition naming a `claim_id` is
   fenced: a mismatch is `:stale_claim` and nothing is saved.
4. **Interrupted and uncertain runs never auto-retry.** An attempt with
   no confirmed outcome reconciles to `interrupted`; unknown external
   facts, a moved base, or a pending external write reconcile to
   `uncertain`. External writes are recorded as intent before they
   happen and as outcome afterwards; an intent without an outcome blocks
   any repeat. Reconciliation stores the observation and derives a
   status — it never dispatches or repeats a write.
5. **Migration and rollback.** `FactoryRunState.migrate!/1` builds v1
   state from legacy `run.json`/`report.json` only when no valid state
   exists (legacy `ready` becomes `uncertain`, a missing report becomes
   `interrupted`, and the migration is recorded). Rollback is deleting
   `run-state.json`: every reader falls back to the legacy files, and
   no other file changes.

## Deferred, with reasons

- **Multi-controller fencing beyond claim IDs, SQLite/PostgreSQL, and an
  event log.** The factory runs one controller on one Mac; the claim
  fence covers the demonstrated stale-claim case. Storage choice stays
  gated on demonstrated need (see `docs/PLAN.md` phase 2).
- **Driving delivery ticks from `run-state.json`.** `delivery.json`
  keeps working; migrating its steps is a separate change once this
  model has run against real interrupted runs.

## Tests

`scripts/factory_run_state_test.exs` proves interrupted workers, stale
claims, moved bases, and uncertain external outcomes (including pending
writes), plus monotonic attempts, invalid transitions, legacy migration
idempotence, and mode/`0600` durability. The console test pins reading
the attempt number from `run-state.json` and rejecting other schemas.
