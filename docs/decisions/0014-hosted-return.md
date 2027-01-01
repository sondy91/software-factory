# ADR 0014: Hosted return from a local attempt

Date: 2026-12-31

Status: accepted. Implemented in `scripts/hosted_return.exs`
(`HostedReturn`), with continuity tests in
`scripts/hosted_return_test.exs`.

## Context

AS-100 moves a stopped hosted task to a local model. A task that was
usefully continued locally still needed an explicit, auditable way back to
hosted Codex without losing the run, dispatch, worktree, changes, test
evidence or next action, and without creating a second writer or pull
request.

## Decisions

1. **Preserve, do not rewrite.** The local `local-handoff.json` checkpoint
   and `continuation.json` intent remain untouched. A new
   `hosted-return.json` checkpoint records the previous attempt, the actual
   local model from the intent, a SHA-256 of the local checkpoint, the run
   base SHA and a fresh return attempt.
2. **Sanitized summaries only.** Hosted return reuses
   `LocalHandoff.checked!/1`, so credentials, authentication arguments and
   raw transcript shapes are rejected from the five checkpoint lines. No
   credentials or transcripts are written.
3. **Stop first, then recheck hosted use.** The local writer lock,
   controller lock and issue claim must be absent, the run, outcome and
   review records must be unchanged, and the dispatch must still be blocked
   with no delivery begun. `FactoryUsage.check/3` for `codex` must report
   `available`; limited, unknown or stale readings preserve the checkpoint
   and write no decision.
4. **One-use operator decision.** `decide` writes an expiring
   `hosted.return` decision bound to the plan digest. The digest covers
   the checkpoint, identity, binding, previous local attempt and model.
   The decision is the operator's data-sharing approval for the sanitized
   checkpoint and worktree. `start` rechecks usage, the decision and the
   checkpoint bytes, consumes the decision once and writes
   `hosted-return-intent.json` before launching.
5. **Reuse hosted fences.** Launch uses `continue-worker.sh`, which
   acquires the issue claim, creates the controller lock and refuses a
   local writer lock. A failure retains the intent, decision consumption,
   locks and claim for reconciliation; a retry needs archived records and
   a fresh checkpoint. No commit, publication or tracker change is made,
   so existing snapshot, resolution, review and publication gates are
   unchanged.

## Tests

`scripts/hosted_return_test.exs` runs a real local attempt followed by a
hosted return on one fixture task and proves the local change, hosted
result, distinct attempts and actual local model, unchanged local
checkpoint and intent, blocked dispatch, unchanged HEAD and no claim left.
It also covers limited, unknown and stale usage preserving the checkpoint,
a tampered local or hosted checkpoint, a live local writer lock, and an
interrupted transfer that retains its intent and requires a fresh attempt
after reconciliation. These are simulated launchers, not live Codex
evidence.
