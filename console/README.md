# Local console

Use Elixir 1.19.5 built for Erlang/OTP 28 and Erlang/OTP 28.5, matching repository CI. From the repository root:

```sh
cd console
mix local.hex --force
mix local.rebar --force
mix deps.get --check-locked
mix phx.server
```

Open <http://127.0.0.1:4000/> for the needs-attention inbox; `/runs/:id` shows one run. The socket binds to IPv4 loopback. Serving is off by default and enabled by `mix phx.server`.

## Selected run roots (AS-80)

With no roots configured the inbox shows synthetic fixtures. Configure a small explicit set of local run roots and the inbox reads only those:

```sh
FACTORY_CONSOLE_RUN_ROOTS="$HOME/Library/Application Support/SoftwareFactory/queue/runs" mix phx.server
```

A root is one run directory containing `run.json` and `report.json`, or a parent such as `queue/runs` whose subdirectories are run directories. The adapter reads only `run.json`, `report.json`, `commit.json`, `operator-review.json`, and (when present) the controller-owned `run-state.json` (ADR 0012), each size-bounded (256 KiB) and re-checked after reading. A valid `run-state.json` supplies the attempt number; legacy runs without one keep `attempt: nil`. Symlinked roots, directories, or files, missing or malformed records, issue mismatches, and oversized files are reported as unreadable instead of guessed at. Navigation and refresh only re-read local files; nothing is written.

Local records carry no structured test, CI, or pull-request result, so they always show `tests: :missing`, `ci: :missing`, and no PR. A `ready` report therefore classifies as `:uncertain` (or `:stale` when old), never `:review_ready`. Free-text test output is never rendered. The layout follows the AS-78 wireframe: a needs-attention list with human status labels, reason lines, and ages; a selected-run detail beside the list on desktop and replacing it under 900px with a sticky Back control; disabled, non-operational decision placeholders; and separate stage and freshness labels. Arrow Up/Down move between rows and Tab reaches filters, rows, links, and Back. It is not a complete sanitizer.

This development endpoint uses a public signing key, plain HTTP, and no authentication. Privileged UI actions are not enabled: [ADR 0012](../docs/decisions/0012-operator-approval-isolation.md) requires a separate controller-held HMAC approval bound to one run and action, proven by `scripts/operator_approval_test.exs`, before any mutation route may be added. Other software on the host can reach it. Keep it on loopback. Loopback limits inbound reachability. It does not enforce process isolation, outbound restrictions, or access control. Hex and Rebar setup and dependency download need network access on a fresh machine. The application itself has no database, dispatch process, outbound service clients, mutation routes, browser socket, or decision events.

## Fixture model

`FactoryConsole.Fixtures.snapshots/1` returns immutable synthetic observations using the reference time passed in. `FactoryConsole.Run.classify/3` uses a caller-selected freshness window in seconds. An absent observation is unavailable. An observation older than the window is stale, even if it previously had passing results. In a current observation, a failed check reports failure. Review readiness requires explicit local test and CI passes plus a PR reference. Missing evidence makes a review-ready claim uncertain. Blocked fixtures carry a problem and suggested remedy as text only.

`FactoryConsole.RunDetail.project/3` prepares one selected observation for the
run-detail view. Use its classified status for the status badge; its evidence
fields are what the snapshot recorded, even when that snapshot is stale.
The projection does not fetch evidence or mutate a run.

`FactoryConsole.RunInbox.rows/4` provides the default needs-attention list,
a review-ready filter, and an all-runs filter for supplied observations. It uses
the classified status rather than inferring readiness from individual evidence
fields. Decisions, blockers, and failures sort first; within a status, the oldest
observation sorts first.

## Checks

From `console/`, after installing the toolchain and dependencies:

```sh
export MIX_ENV=test
mix deps.get --check-locked
mix format --check-formatted
mix compile --warnings-as-errors
mix test
```

The `Repository quality` workflow runs these commands. ExUnit exercises the Phoenix endpoint in process with serving disabled, so routine tests require no listener or service credentials.

## Security limits (AS-79)

- Binds to IPv4 loopback only (`127.0.0.1:4000`) and serves over plain HTTP with a public fixture signing key and no authentication. Any same-user process or a browser already on the host can reach it; loopback does not isolate processes, restrict outbound network, or authenticate the operator.
- The console renders synthetic fixtures by default, or only explicitly configured local run roots. Navigation and refresh re-read local sources only; there are no mutation routes, forms, dispatch, approval, tracker, or GitHub clients, and no raw logs, secrets, or transcripts are displayed (free-text test output is never rendered from local records).
- Future decision controls are disabled placeholders only. Approval requires the separate controller-held HMAC boundary in ADR 0012 before any mutation route may be added.

## Verification notes (AS-79)

- Desktop and narrow layouts, keyboard flow, and loading/error states are covered by ExUnit rendering tests plus stylesheet assertions: the split layout appears at 900px and above, the list is hidden and Back is sticky below it, focus uses a 3px outline, and unreadable/empty/unavailable states render distinct copy. No pixel screenshots were captured in this offline evaluation; the operator should capture desktop and narrow screenshots when attaching evidence to the PR.
- Contrast was computed from the palette in `priv/static/css/console.css`: body text 17.4:1, muted text 9.7:1, status badges 14.1-15.9:1, links 8.6:1, disabled controls 5.6:1, and the focus outline 6.0:1 against white. All exceed 4.5:1 for text and 3:1 for large or outline use.
- Read-only navigation is exercised by tests that dispatch GET requests for inbox, detail, filter, and selected states and assert no mutation affordances; the endpoint has no write routes and no sockets other than the LiveView socket.
