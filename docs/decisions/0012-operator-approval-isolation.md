# ADR 0012: operator/controller authentication and worker isolation

Date: 2026-12-31

Status: accepted for the proof gate; privileged UI actions remain disabled.

## Context

[AS-80](../../console/README.md#selected-run-roots-as-80) evaluated the
read-only console and found only loopback binding, a public signing key, and
no authentication. Other software on the host can reach the endpoint, and
the worker and controller run as the same macOS user. Loopback therefore
limits inbound reachability only; it proves neither operator identity nor
isolation. The console reads only size-bounded local files and has no
mutation routes, so that observation is the starting point, not a control.

## Decision

**Deny by default.** Every privileged action needs a fresh, signed approval
checked by the controller before any effect. Anything missing, malformed,
unregistered, expired, changed, replayed, or interrupted is denied or
parked; there is no fallback based on the operating-system user, a browser
origin, a worker report, or a file's presence.

- **Authentication is a principal, not a UID.** The approver and requester
  are distinct named principals. A shared macOS user proves nothing, because
  the worker runs as that user too. The operator/controller process holds
  an HMAC secret of at least 16 bytes and the approval store; the worker
  holds neither and never sees the secret.
- **Approval binds one precise run and action.** `OperatorApproval` signs
  the run ID, action (only `dispatch`, `publish`, `retry`, `defer`), a
  SHA-256 digest of the canonical inputs, requester, approver, issued and
  expiry times (TTL 1–300 seconds), and a unique nonce. Changing the run,
  action, or any input after approval invalidates it.
- **Self-approval is denied.** Issuing requires `approver != requester`
  regardless of shared OS user. A forged approver field fails the signature
  or the store digest check.
- **Consumption is atomic and single-use.** `begin/5` verifies signature,
  expiry, binding, and store state, then transitions `issued -> executing`
  in the controller process, which must serialize calls. A second `begin`
  is a replay and is denied. `complete/2` finishes an executing approval.
  `interrupt/2` parks it permanently: reconcile first, then obtain a new
  approval. Nothing retries an interrupted approval automatically.
- **Isolation is layered, and none of it is a sandbox claim.** The worker
  stays in its own workspace under the existing sandbox profile (no network,
  home-directory denial, no credentials) and the console stays read-only on
  loopback. This ADR adds only the authentication/capability layer; it does
  not claim process, filesystem, or OS-user isolation against a hostile
  worker, and does not enable distributed Erlang, worker execution inside
  the controller VM, or any new route.

## Proof

`scripts/operator_approval_test.exs` (run by `npm run qa:elixir`) proves
each case: distinct-principal approval consumes once; self-approval and
same-user/forged-signature bypass are denied; expiry at the deadline,
changed run/action/inputs, and replay are denied; interruption parks and
blocks replay and completion; unknown actions, duplicate nonces, weak
secrets, and malformed inputs fail closed. No privileged UI action is
enabled until these tests pass and this decision is recorded; both hold,
and the console still exposes only GET routes (see
`console/test/boundary_test.exs`).

## Refinement from AS-80

AS-80 showed the console's only boundary was reachability, with a public
signing key and no identity. This decision therefore does not reuse the
console's signing key or loopback binding as authentication, requires a
separate controller-held HMAC secret, and keeps the UI read-only until a
future issue wires `OperatorApproval` into the controller behind an
authenticated, non-worker channel. The existing scoped-access prototypes
(`docs/SCOPED-ACCESS.md`) proved one-shot decisions locally but did not
authenticate an approver or bind a general run/action; this gate fills
that gap for approval only.

## Alternatives

| Alternative                         | Reason not chosen                                                           |
| ----------------------------------- | --------------------------------------------------------------------------- |
| Trust the macOS user or loopback    | Worker and controller share the user; any host process can reach loopback.  |
| Reuse the console signing key       | It is public and fixture-only; it cannot authenticate an operator.          |
| Approve by file or worker report    | Files and reports are untrusted worker-writable data.                       |
| Long-lived API token for the worker | Not bound to one run, action, or inputs; replayable until revoked.          |
| Separate OS user / VM now           | Stronger isolation, but no evidence yet requires it; keep as the next gate. |

## Consequences

- `npm run qa:elixir` covers the gate offline; `npm run qa` is unaffected.
- Wiring privileged actions still needs an authenticated operator channel
  and a controller-side store that survives restart; until then approvals
  are in-memory proof only and interrupted runs park for reconciliation.
