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

## Worker handoff (AS-75)

The AS-74 receipt experiment above remains standalone. The factory handoff now
uses `WorkerAccess` for one different, useful read: return the approved `base_sha`
from the operator's run record so a worker can compare its checkout with the
selected base. No worker-selected path, shell, network, credential or write is
available. Only the 40-character revision is returned to the operator, who can
relay that value to the worker. Execution never changes the source record.

The launcher supplies `FACTORY_EVAL_RUN_BINDING` (SHA-256 of the absolute run root,
as in `operator-review.json`). Use a canonical absolute run root; alternate symlink
spellings can cause a binding mismatch and fail closed. The worker writes a JSON object to
`.factory-worker-access.json` in its workspace, for example:

```json
{
  "id": "base-check-1",
  "run": "operator-supplied-run-binding",
  "operation": "read",
  "target": "run.base_sha",
  "reason": "Compare my checkout with the selected base",
  "evidence": "The task needs the controller-approved base revision",
  "expires_at": 1900000000
}
```

Use a real Unix expiry within 300 seconds of intake; the example grants nothing.
The file is limited to 16 KiB, text fields to 4096 bytes, and extra fields fail
closed. A regular file is required. Run, operation and target must match fixed
policy. Common secret patterns and control characters are rejected; these checks
are not a complete sanitizer. Expired requests remain reviewable but cannot open
an access session. `FactoryRun.review!/1` reads this untrusted input after the controller
stops and preserves the exact request, evidence and expiry in the private
`operator-review.json`. Subsequent changes stop review for reconciliation.
Keep all access files out of Git; for scratch repositories without this repo's
ignore rules, the operator must add the filename to `.git/info/exclude`.

In an operator-owned IEx runtime, load the trusted checkout, suppressing the CLI:

```elixir
System.put_env("FACTORY_RUN_TEST", "1")
Code.require_file("scripts/factory_run.exs")
review = FactoryRun.review!(root)
request = review["access_request"]
# Inspect exact request as untrusted data; do not evaluate worker text.
{:ok, session} = FactoryRun.access_session!(root)
:ok = WorkerAccess.decide(session, request, :approve)
{:ok, %{base_sha: revision}} = WorkerAccess.execute(session, request)
```

Only the BEAM process opening the session can decide or execute; normal calls
from another process return `not_operator`. Worker files cannot supply a verdict,
operator identity, executable function or approval. Use `:deny` to reject; missing,
denied, expired, changed and consumed decisions cannot execute. This is a local
operator-session identity, not a remote identity provider or human login. The
operator must inspect the exact request before calling decide.

The trust boundary is the operator-owned VM and private run root, **outside the
worker's writable/readable sandbox**. Never execute worker code inside this VM,
enable distributed Erlang, or load these modules from a worker-modified checkout.
BEAM messages and introspection are not security boundaries against hostile code
inside the VM. Same-user macOS processes can potentially read/modify files or
attach to processes; mode bits alone do not authenticate an operator or enforce
this separation. Use an independently enforced sandbox or separate OS identity
before relying on this against a hostile worker. This implementation does not
configure that isolation or claim the current evaluation enforces it. A worker
with direct access to the private root could bypass this boundary entirely.

A private exclusive `access-session.jsonl` fences the entire run against reopening,
including a new request ID. It preserves exact pending input and subsequent
verdicts. Approval is consumed before reading; changed source data or read errors
leave `uncertain`. Interrupted sessions, missing responses and existing journals
require manual reconciliation, never automatic retry or journal deletion. Preserve
the root and inspect the journal, review and source. Writes are not a power-loss
transaction; no durable exactly-once claim is made. After reconciliation, a new
operator-authorized run is necessary for another request. Review collection alone
never performs an access operation or expands policy.

The end-to-end handoff and negative tests are in `factory_run_test.exs`, including
worker self-approval, missing/denied/changed/expired decisions, policy escapes,
source changes, interruption and replay. Run `npm run qa:elixir`. These tests prove
local program behavior, not the host sandbox configuration.

## Bounded worker continuation (AS-76)

The operator may now deliver the fixed read and start **one new Codex session** in
that same selected workspace. This is an explicit continuation, not a native
resume: Symphony's recorded session can combine thread and turn identifiers, so
we do not guess a Codex thread ID. The original run, issue UUID/key, exact request
and evidence, stopped native session, blocked report and outcome remain in the
private review and continuation records. The new logical identity is
`<run-binding>:continuation-1`; native Codex JSON events, including its new thread
identity when emitted, are retained in `continuation-output.jsonl`.

Use a trusted checkout and the operator-owned IEx process described above:

```elixir
review = FactoryRun.review!(root)
# Inspect request, evidence, blocked report and worker_outcome; no access executes.
{:ok, access, binding} = FactoryRun.continuation_session!(root)
request = review["access_request"]
# Explicit operator decision; use :deny to reject without starting a worker.
:ok = WorkerAccess.decide(access, request, :approve)
:ok = WorkerAccess.continue(access, request, binding)
```

Choose this entry point instead of `access_session!`/`execute` when continuation is
intended. A legacy read-only access session cannot launch a worker. A blocked
report and a matching finished/blocked outcome with an available native session
are required. Missing outcomes remain reviewable but cannot continue. Legacy saved
reviews without an outcome remain usable for their original delivery flow but cannot
authorize this continuation. Existing review records are not rewritten. A live
controller lock prevents intake. Failed controller exits can retain issue claims;
the operator must verify that the controller **and its worker descendants** have
stopped and reconcile the existing claim using the existing claim procedure
before launching. A vanished lock or exited launcher alone does not prove this.

Decisions and delivery bind the complete request and lineage, not just its ID.
Changed report, source record, outcome, review, lineage or request fails closed.
Denial, expiry and prior consumption grant nothing. Approval is consumed before
the read and an exclusive `continuation.json` intent is written before launch.
The intent includes the fixed approved result and exact lineage. The launcher
uses the same issue claim registry and controller lock as the original launcher;
an existing claim prevents another worker for this selected issue, even in a
different run root. Callers must use that same registry; it is not a distributed
lock or a factory-wide limit for unrelated issues. GenServer serialization and
the exclusive access journal prevent parallel calls and duplicate delivery for
this run. No new request or second continuation is accepted within it.

The fixed launcher runs `codex exec` with a fresh session, approval mode `never`,
`workspace-write` and sandbox network access disabled. It loads the dedicated
profile's configuration and applicable rules; inspect these before use. It passes only the fixed base revision and lineage with instructions to
continue the existing task using the workspace's blocked report and changes.
It does not transfer the old conversation. If that context is insufficient the
worker must report blocked again. It does not pass request evidence as executable
instructions, load Linear credentials, add filesystem paths, or enable a bypass
sandbox mode. Its environment contains only PATH, HOME and the dedicated
CODEX_HOME. Model authentication still uses that profile; use a minimal dedicated
profile, trusted executable/PATH, and inspect project configuration separately.

The attempt has a 300-second controller deadline and no retry loop. Nonzero exit,
timeout, crash or missing response leaves an uncertain journal/intent and may
leave a claim, lock or descendant process. Deadline termination targets the
launcher, not a guaranteed complete process tree. Preserve all records and stop
and reconcile descendants before any new run. Do not delete fences to retry.
A zero exit means the harness exited successfully, not that the task or its tests
passed. Inspect its updated worker report, diff and native events. Original
report/review evidence stays immutable; the existing validation/commit/publication
gates reject runs with a continuation intent until the operator reconciles them.
There is no automatic publication, report replacement, resolution or tracker change.

After the continuation and its descendants have stopped, the operator can inspect
the new report, event log, changes and tests alongside the preserved original records.
If the work is complete, use the standalone `commit_factory_result.exs` preview and
reviewed-hash handoff described in [the evaluation preflight](AS-56-PREFLIGHT.md#hand-the-result-to-review),
then use the standalone publisher with explicit reviewed evidence. This manual route
does not modify or remove the continuation fence; it is not an automatic resume of
the coordinator's delivery gates. If anything is uncertain, preserve the workspace
and reconcile before committing or attempting another run.

Actual isolation remains a native child process plus requested Codex sandbox
settings. This code does not configure or prove an independent macOS sandbox,
restrict same-user host access, or authenticate a human operator. In particular,
`workspace-write` alone does not ensure that the private run root, HOME or profile
are unreadable. The earlier requirement for an independently enforced boundary
between worker and operator runtime still applies. Do not rely on these flags as
proof of credential protection or hostile-worker containment. OS isolation and
provider/network behavior need a separately observed live evaluation before a
security claim. This feature approves only the fixed read, not additional shell,
filesystem, network or credential privileges for the continued task.

`worker_continuation_test.exs` exercises review through decision, fixed result,
launcher and continuation using a fake Codex executable that performs a local
write. It also covers denial, expiry, stale lineage/request/outcome, active locks,
existing claims, duplicate delivery, failed launch and restart fences. The full
suite covers source changes and operator caller identity. These are local protocol
and process tests, not a live model run or proof of OS isolation.

An operator also ran a disposable real-Codex proof with a synthetic issue and
40-character test revision. After the operator approved the fixed read, a new
session wrote the exact revision into a local file and reported ready. An earlier
proof exposed an open-stdin hang; the launcher now supplies EOF and that interrupted
proof's claim and logs were retained for reconciliation. This proof did not open a
PR, establish native-session resumption, or verify hostile-worker isolation.
