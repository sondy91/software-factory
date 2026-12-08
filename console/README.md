# Local console foundation

Use Elixir 1.19.5 built for Erlang/OTP 28 and Erlang/OTP 28.5, matching repository CI. From the repository root:

```sh
cd console
mix local.hex --force
mix local.rebar --force
mix deps.get --check-locked
mix phx.server
```

Open <http://127.0.0.1:4000/> for the placeholder. The socket binds to IPv4 loopback. Serving is off by default and enabled by `mix phx.server`. The wireframe review gates any operator inbox or run-detail layout.

This development endpoint uses a public signing key, plain HTTP, and no authentication. Other software on the host can reach it. Keep it on loopback and use synthetic data only. Loopback limits inbound reachability. It does not enforce process isolation, outbound restrictions, or access control. Hex and Rebar setup and dependency download need network access on a fresh machine. The application itself uses in-memory fixture values, with no database, dispatch process, outbound service clients, mutation routes, browser socket, or decision events.

## Fixture model

`FactoryConsole.Fixtures.snapshots/1` returns immutable synthetic observations using the reference time passed in. `FactoryConsole.Run.classify/3` uses a caller-selected freshness window in seconds. An absent observation is unavailable. An observation older than the window is stale, even if it previously had passing results. In a current observation, a failed check reports failure. Review readiness requires explicit local test and CI passes plus a PR reference. Missing evidence makes a review-ready claim uncertain. Blocked fixtures carry a problem and suggested remedy as text only.

`FactoryConsole.RunDetail.project/3` prepares one selected observation for a future
run-detail view. Use its classified status for the status badge; its evidence
fields are what the snapshot recorded, even when that snapshot is stale.
The projection does not fetch evidence or add a route or action.

`FactoryConsole.RunInbox.rows/4` provides the default needs-attention list,
a review-ready filter, and an all-runs filter for supplied observations. It uses
the classified status rather than inferring readiness from individual evidence
fields. Decisions, blockers, and failures sort first; within a status, the oldest
observation sorts first. This does not add a console page or actions.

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
