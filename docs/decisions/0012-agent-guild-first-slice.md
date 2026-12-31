# ADR 0012 — Agent Guild first slice: one evidence-backed quest

Date: 2026-12-31

Status: accepted for the first slice. Implemented in
`console/lib/factory_console/guild.ex` and
`console/lib/factory_console/guild_live.ex`.

## Decisions

1. **Stable feature outcome ID.** A quest is the canonical factory outcome
   from ADR 0004: `linear:<Linear issue UUID>`. Many runs, attempts, and PRs
   map to one outcome; the projection counts one verified outcome.
2. **Trusted evidence.** Only authenticated GitHub reads (checks and merge)
   and recorded human decisions via the factory host (criterion acceptance,
   candidate review, reopen/revert) verify an outcome. Worker reports are
   commentary and are rejected as verification. Unknown schema or policy
   versions, wrong candidate, repository, PR, or base are unsupported.
3. **Reopened or reverted work.** A trusted `outcome.reopened` returns the
   projection to unverified; `outcome.reverted` withdraws it. History and
   provenance are retained. A later complete trusted set verifies the same
   outcome again; pre-correction evidence cannot re-verify it.
4. **Logical worker identity.** A worker has a stable `worker:<id>` separate
   from provider, model, session, and execution credentials. Provider or
   session switches append history under the same ID. No progression changes
   permissions.
5. **Additive and read-only.** The guild projection is pure and the console
   view writes nothing. Dispatch, review, approval, and merge policies are
   unchanged; no action is granted by a quest or completion.

## First milestone

One synthetic verified quest (mirroring
`docs/fixtures/factory-outcome-evidence.json`) and the real AS-104 check and
merge facts (human acceptance unknown, therefore unverified) are shown for
one persistent worker whose session switches from Codex to Grok. Replay of
the same observations reconstructs the same projection. Live Linear/GitHub
fetching, durable storage (AS-82), and an accomplishment ledger are later
slices; this slice does not claim them.
