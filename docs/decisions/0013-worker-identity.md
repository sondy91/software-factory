# ADR 0013: Logical worker identity separate from runtime

Date: 2026-12-31

Status: accepted. Implemented in `scripts/factory_worker_identity.exs`
(`FactoryWorkerIdentity`), with attempt attribution validated by
`scripts/factory_run_state.exs`.

## Context

Runs recorded only the harness, model, provider, and session of each
attempt. A worker that moved from hosted Codex to a local Ollama model,
or to Grok, looked like a different worker, and there was no stable
identity to attach history to across a restart. [AS-82](0012-durable-run-state.md)
owns durable run/attempt state, and [AS-58](../SCOPED-ACCESS.md) owns
execution identity and authorization; this decision adds neither a
database nor a new service.

## Decisions

1. **One profile, one stable ID.** A controller-owned profile under
   `workers/<worker_id>.json` holds `worker_id`, `name`, `role`, and
   timestamps. Files are written atomically with mode `0600`, refuse
   overwrite on creation, and reload after restart instead of being
   regenerated. Workers never write profile files.
2. **Runtime assignments are separate records.** Each assignment
   records harness, provider, model, host, session, and label, plus
   the choosing `source` (`dispatch`, `fallback`, `retry`, `review`,
   or `continuation`) and `assigned_at`/`ended_at`. A model or
   provider change appends an assignment; it never rewrites the
   profile or earlier assignments.
3. **Attempts carry the same attribution.** `FactoryWorkerIdentity`
   builds the attempt's `"worker"` record for `run-state.json`, and
   `FactoryRunState` validates it (ID shape, allow-listed assignment
   fields, known source). Legacy attempts without a worker record
   stay valid.
4. **Profile data is descriptive only.** Profiles store no
   credentials, tool access, or approval state; profile edits accept
   only `name` and `role`. `FactoryWorkerIdentity.authorization/1`
   returns one fixed controller policy for every identity and role,
   so renaming, re-roling, or re-identifying a worker cannot change
   what it may do. Credentials and approvals stay with the
   controller and harness adapters.

## Deferred, with reasons

- **Automatic dispatch assignment.** Dispatch still chooses harness
  and model per attempt (ADR 0005, ADR 0008); assigning a specific
  logical worker at dispatch needs an operator profile roster and is
  a separate change. The profile and attempt shapes are ready for it.
- **Display in the console.** The console stays read-only on
  `run-state.json` until a future issue surfaces the worker record.

## Tests

`scripts/factory_worker_identity_test.exs` replays two attempts for
one `worker_id` across a hosted-to-Ollama change and a reload,
asserts distinct runtimes, sources, and timestamps, and proves that
role/name/identity changes leave the fixed authorization unchanged
while access-bearing fields are rejected. `npm run qa:elixir`
includes it alongside the run-state suite.
