# ADR 0006: Worker draft publication

Status: proposed, not implemented. Current runtime still uses
controller-published drafts from a single operator-created commit. This ADR records
the intended policy change and its prerequisites; do not rely on it
until implementation and verification are separately proven.

## Decision

A worker may, within a bounded run:

- commit atomically and often, with semantic conventional messages;
- push only its assigned issue branch to the assigned repository;
- open a draft pull request for that branch.

A worker may never:

- push to `main` or any protected branch, or force-push;
- mark a draft ready, merge, or close the issue;
- write to Linear, or use a credential beyond the run-scoped grant.

The independent reviewer decides whether findings remain. Only the
factory/controller promotes a draft to non-draft and moves the issue to
`In Review`, after an independent pass on the exact current head, passing
required CI, and evidence. A worker's own report is never a pass.

## Why the current runtime cannot do this

In Codex `workspace-write`, `.git` is protected by the sandbox itself,
so `git add` and `git commit` fail regardless of credentials. The
factory workflow additionally sets `networkAccess: false`,
`approval_policy: never`, and starts Codex with an allowlisted
environment that excludes `LINEAR_API_KEY` and GitHub tokens. Interactive Codex sessions behave
differently because approvals are granted and network access and
credentials are present. None of this is a Symphony restriction.

## Prerequisites

1. A boundary that lets the worker commit and push safely: the Phase 4
   container (Codex `danger-full-access` inside the container, which is
   then the boundary) or an equivalent runner. Keeping
   `workspace-write` on the host cannot support worker commits.
2. A per-run, short-lived, single-repository credential issued by a
   broker (ADR 0002), scoped to branch push and draft creation only.
   Never a long-lived token in the worker environment or image.
3. Network egress limited to the model endpoint and the assigned
   repository, enforced outside the worker.
4. Controller verification on adoption: PR branch, base, head SHA,
   commit chain, and CI must match the reviewed snapshot before any
   promotion. A worker-created draft is untrusted input until verified.
5. The single operator-created commit remains the fallback until the
   above are proven on a live scratch run.

## Consequences

The controller stops being the only publisher, but remains the only
promoter. Review, promotion, merge, and `Done` gates in `docs/WORKFLOW.md`
are unchanged. If the credential or egress boundary cannot be proven,
the operator commit policy stands and this ADR remains proposed.
