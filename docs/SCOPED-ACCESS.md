# Scoped local access experiment (AS-74)

This standalone Elixir prototype exercises the boundary in [ADR 0002](decisions/0002-agent-authorization.md).
It is not an authorization broker, credential service, or integration with Symphony.
No permission is inferred from a worker report or from this document.

## Operator procedure

Run `iex -r scripts/scoped_access.exs` in an operator-owned process outside the
worker. Choose a new absolute directory under an operator-owned private parent,
outside the worker workspace. Never reuse a session directory. For example:

```elixir
{:ok, session} = ScopedAccess.start_link("AS-74-attempt-1", "/private/tmp/operator-access-new")
request = %{
  id: "request-1",
  run: "AS-74-attempt-1",
  resource: "receipt",
  operation: "create",
  reason: "Need a local receipt for the scoped access experiment",
  evidence: "Worker reports the receipt is absent",
  expires_at: System.system_time(:second) + 120,
  scope: %{content: "approved local operation\n", max_uses: 1}
}
:ok = ScopedAccess.request(session, request)
{:ok, %{request: exact_inputs, verdict: :pending}} = ScopedAccess.review(session, "request-1")
# Inspect exact_inputs, including worker evidence, as untrusted text.
# The operator chooses exactly one explicit verdict; pending grants nothing.
:ok = ScopedAccess.decide(session, exact_inputs, :approve)
:ok = ScopedAccess.execute(session, exact_inputs)
```

Use `:deny` instead of `:approve` to reject. These commands are an example, not
approval for any live request. Only the operator calls decide/execute. There is
no worker-facing endpoint; the operator manually transfers a bounded request.
The run identifier comes from the operator, not an authenticated worker identity.

The exact schema includes request ID, run, relative resource, operation, reason,
expiry in Unix seconds, proposed scope and evidence. Text fields are bounded to
4096 bytes. The only allowed resource is `receipt` within the fresh session root;
the only operation creates fixed content exclusively. Expiry must be within five
minutes. Additional fields, other operations, paths, runs and scopes fail closed.
The operator review returns all inputs unchanged; avoid secrets in worker reports.
Raw evidence remains in process memory and is never written by the audit logger.

Decisions bind the whole immutable request, including evidence. A changed request
with the same ID invalidates the original decision; an unknown ID has no authority.
Expired requests are rejected at decision and execution, even after approval.
Denials cannot be replaced. A new request ID requires a separate operator decision.
Execution consumes approval before the local write, serializes concurrent calls,
and never overwrites an existing receipt. No shell, network, arbitrary path, or
credential lookup is performed. No underlying long-lived credential is needed or
exposed to the model; credential delegation itself remains untested.

## Evidence, isolation and recovery

The fresh root has mode 0700 and `decisions.jsonl` has mode 0600. Records contain
only timestamps, verdicts and SHA-256 bindings of exact request terms. They preserve
pending, approve/deny, invalidated, consumed and completed/uncertain evidence without
raw worker strings, IDs or resource data. The operator correlates a request by
hashing `:erlang.term_to_binary(request)` with SHA-256. This is minimization, not
encryption: low-entropy inputs can be guessed. Rejected malformed/unknown submissions
return typed errors without retaining their contents. Keep evidence private and
apply operator retention rules; do not commit session directories.

A GenServer serializes state; it is not a security sandbox. Neither local filesystem
permissions nor this module prevent another process running as the same user from
modifying files or invoking trusted code. The parent path and all ancestors must be
operator controlled, with no worker writes or symlink replacement. The prototype
does not authenticate callers, identify an approver, constrain a hostile host,
restrict worker network access, or enforce the evaluator's sandbox configuration.
Do not expose its API, process, or files to the worker. Real deployment requires
independent OS isolation and authenticated operator/controller channels first.

State is in memory, with no automatic restart or retry. An existing root prevents
session reuse. After a crash, filesystem error, missing response or `:reconcile`,
stop execution; preserve the private root and inspect the receipt and decision
record manually. An audit entry can precede a failed operation, and append/write
are not an atomic transaction or guaranteed durable across power loss. Never infer
success from consumed or retry an uncertain action. Reconcile first, then create a
fresh run/root and obtain a new decision if another experiment is warranted.
No exactly-once, general policy, durable replay protection across new sessions,
revocation service or secure credential brokering is claimed.

## Local proof

Run `elixir scripts/scoped_access_test.exs` for the focused experiment, and
`npm run qa:elixir` for formatting, warning checks and all standalone suites.
Tests use temporary directories, no network and no credentials. They exercise real
local receipt writes, denial, exact input binding, expiry, malformed/out-of-scope
requests, replay, concurrency and reconciliation after a target already exists.
These checks prove module behavior, not OS isolation or an authenticated workflow.
