# Brokered issue read (AS-83)

This page documents the one brokered action proved by AS-83. The
decision record is [ADR 0014](decisions/0014-brokered-issue-read.md);
the earlier boundaries it refines are
[ADR 0012: durable run state](decisions/0012-durable-run-state.md) and
[ADR 0012: operator approval isolation](decisions/0012-operator-approval-isolation.md).
The standalone credential-less prototypes remain in
[SCOPED-ACCESS.md](SCOPED-ACCESS.md); this broker is not yet wired
into live dispatch.

## Chosen read

One fixed-scope read, chosen for a worker continuation: the current
state of the run's own assigned issue.

- Operation: `read`, target `issue`, bound to the policy `run` and
  `issue_id`. No other operation, target, issue, or PR lookup exists.
- Released fields only: `identifier`, `title`, `state`, `assignee_id`,
  `url`. The upstream record is queried for only these fields and then
  projected through an allowlist; descriptions, comments, labels, and
  any extra fields are dropped.
- Assignment gate: the result is released only when the upstream
  record's assignee is the policy owner. Unassigned records return
  `:not_assigned` and release nothing.

## Flow

1. The worker submits a typed request (id, run, issue, reason,
   evidence, expiry within five minutes). Requests are validated and
   sensitive-looking text is rejected. One request per broker session;
   a duplicate id is a replay.
2. The owning operator/controller process reviews the exact request.
   Pending grants nothing. An explicit `:approve` or `:deny` is
   recorded; denial cannot be replaced.
3. On execute, the approval is consumed before any external read.
   The broker's fetcher (the only code that reads `LINEAR_API_KEY`,
   inside the broker process) returns the upstream record; the broker
   projects and releases the filtered result. A second execute is
   rejected.
4. On continue, the broker calls its delivery callback with the
   filtered result and accepts only a delivery reporting a draft PR
   with `review: "passed"`. Exactly one continuation is allowed; a
   non-draft or unreviewed delivery is rejected and an uncertain
   delivery outcome is fenced for reconciliation. Merging stays
   manual.

## Failure handling

- Denial: execute and continue return `:not_approved` /
  `:not_completed`; the fetcher and delivery callback never run.
- Expiry: requests expire within five minutes and are re-validated at
  decision, execution, and continuation; expired actions invalidate
  the request.
- Replay: duplicate request ids and second executions or continuations
  are rejected; the session root cannot be reused after a restart.
- Uncertain external outcomes: fetcher errors or exceptions,
  malformed upstream shapes, and delivery errors that may have had an
  effect record `:uncertain` in the digest-only journal and return
  `:reconcile`. Stop, preserve the private session root, and reconcile
  before starting a fresh session. No exactly-once guarantee is
  claimed.

## Boundaries

The broker is a BEAM process, not an OS sandbox. It holds no worker
credentials, offers no shell, network access beyond the broker's own
fetcher, filesystem paths, or write operations, and makes no tracker
or merge changes. `IssueReadBroker.linear_fetcher/0` is the only
credential path and is untested against the network; tests inject
fake fetchers and deliveries. The journal is mode `0600` in a mode
`0700` root and contains only request digests and statuses.
