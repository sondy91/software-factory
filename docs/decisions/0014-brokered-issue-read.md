# ADR 0014: One brokered read of an assigned issue

Date: 2026-12-31

Status: accepted. Implemented in `scripts/issue_read_broker.exs`
(`IssueReadBroker`), tested by `scripts/issue_read_broker_test.exs`.

## Context

AS-83 follows the durable run-state work ([ADR 0012](0012-durable-run-state.md))
and the operator approval / worker isolation boundary
([ADR 0012](0012-operator-approval-isolation.md)). Those phases proved
restart fences and operator decisions, but the only credential-adjacent
reads were a local file (`run.base_sha`) and the host push broker. No
worker could obtain a fresh, brokered fact about its own issue without
a credential leaving the controller.

## Refinement of scope

The earlier phases deliberately kept scope narrow; AS-83 refines rather
than widens it:

- One read, not a general broker: `read` of the single issue bound to
  the run (`target: "issue"`). No writes, no shell, no arbitrary
  resource, no other issue or PR lookup.
- One use, one continuation: a fresh broker session holds one request,
  executes at most once, and continues at most once.
- Credentials stay with the broker: `linear_fetcher/0` reads
  `LINEAR_API_KEY` only inside the broker process and selects only the
  projected fields upstream. Workers and tests never see the token;
  tests inject a fake fetcher.
- Filtered result: only `identifier`, `title`, `state`, `assignee_id`,
  and `url` are released, and only when the upstream record is assigned
  to the policy owner. Descriptions, comments, and any other upstream
  fields are dropped by the allowlist projection.
- Delivery stays reviewed and manual at merge time: `continue/2`
  accepts only a delivery reporting a draft PR whose independent review
  passed. Nothing here merges, promotes, or changes tracker state.

## Decisions

1. **Operator-owned session.** `IssueReadBroker` is a GenServer owned
   by the starting (operator/controller) process. Requests may be
   submitted by anyone, but review, decide, execute, and continue
   require the owner; other callers get `:not_operator`.
2. **Consume before fetch.** Approval is recorded as consumed before
   the fetcher runs. Fetcher errors, exceptions, malformed upstream
   shapes, and delivery failures that may have had an external effect
   record `:uncertain` and return `:reconcile`; they are never retried
   in-session. Restarting on an existing session root stops with
   `:reconcile`.
3. **Exact-request binding and short expiry.** Requests are validated
   at submission, decision, execution, and continuation (exact map,
   bound run/issue, five-minute window, sensitive-looking text
   rejected). A changed request invalidates the approval.
4. **Digest-only journal.** The private session root is mode `0700`
   and `broker-session.jsonl` is mode `0600`. Records contain only a
   SHA-256 binding of the request and a status, never worker text,
   upstream data, or credentials.

## Deferred, with reasons

- Wiring this broker into live dispatch/continuation. The live
  continuation still uses the local `run.base_sha` read; this module
  proves the brokered pattern offline with injected fetchers and a
  fake delivery, so no live credential path is exercised in tests.
- General policy, revocation, and multi-action sessions. One action
  per session is the demonstrated need; anything broader needs its
  own evidence and decision.
- Automatic merge or promotion. Merging stays manual per
  [ADR 0007](0007-unattended-delivery.md).

## Tests

`scripts/issue_read_broker_test.exs` proves the end-to-end flow
(request, pending review, denial default, filtered execution, one
continuation to a reviewed draft), denial, foreign callers, replay,
session binding, out-of-scope requests, changed-request invalidation,
expiry before and after approval, unassigned upstream records,
uncertain upstream and delivery outcomes, non-draft/unreviewed
delivery rejection, restart fencing, and Linear normalization.
`npm run qa:elixir` includes the suite.
