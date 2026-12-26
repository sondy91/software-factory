# Software Factory

A local software factory that turns opted-in Linear issues into reviewable
GitHub draft pull requests, with test evidence from the worker run and CI.
A controller — not the worker — decides eligibility, claims issues, and
records state transitions. Workers leave changes uncommitted; an operator
reviews a snapshot, commits it, publishes a draft PR, and only then moves
the issue toward review.

**Status:** the current implementation runs on macOS with a pinned, patched
upstream [OpenAI Symphony](https://github.com/openai/symphony) checkout,
Codex, one controller, and one target repository at a time. The local
queue and a macOS LaunchAgent service can pick up opted-in issues. The
operator console is a read-only Phoenix/LiveView foundation. Automatic
merging is not enabled.

## Before you start

- This is a **personal, single-operator** factory. It is not yet
  multi-tenant, and it is not a security sandbox: the Codex workspace
  sandbox is the worker boundary. Verify the sandbox on your machine
  before giving a worker credentials or network access (see
  [docs/AS-56-PREFLIGHT.md](docs/AS-56-PREFLIGHT.md)).
- **Container dispatch is disabled.** PR #51 exposes broker credentials
  to the worker and permits publication without an approved plan. Use the
  existing native path only after its own preflight. See
  [the containment evidence](docs/evidence/AS-136-container-containment.md).
- The worker never pushes, opens PRs, or writes to Linear. Publishing
  always requires an explicit operator approval of a reviewed plan.
- A run root, worker workspace, and logs may contain sensitive data. Keep
  them private and outside version control.

## Prerequisites

| Tool                    | Version / notes                                                                                                                                                                                                                                         |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| macOS                   | The runtime paths (LaunchAgent, Keychain, `~/Library/Application Support`) are macOS-specific.                                                                                                                                                          |
| Git + GitHub CLI (`gh`) | Authenticated `gh`, plus SSH access to the target repository.                                                                                                                                                                                           |
| Node.js                 | 24 or later (repository checks only).                                                                                                                                                                                                                   |
| Elixir / Erlang         | Elixir 1.19.5 on Erlang/OTP 28 via [mise](https://mise.jdx.dev/) for the Symphony checkout (`elixir/mise.toml`). The factory's own scripts run on the system `elixir`; the LaunchAgent service invokes the pinned toolchain explicitly via `mise exec`. |
| Codex CLI               | Installed on `PATH`, with a dedicated `CODEX_HOME` (see below).                                                                                                                                                                                         |
| Linear API key          | Read-only for preflight; read + write to the team for queue/service runs.                                                                                                                                                                               |
| Upstream Symphony       | A separate checkout at the pinned commit (see [Prepare the patched Symphony checkout](#3-prepare-the-patched-symphony-checkout)).                                                                                                                       |
| pre-commit              | For repository quality checks (`brew install pre-commit` on macOS).                                                                                                                                                                                     |

## 1. Clone and verify the repository tooling

```sh
git clone <your-fork-or-this-repo>.git software-factory
cd software-factory
npm ci --ignore-scripts
pre-commit install
npm run qa
npm run qa:elixir
```

`npm run qa` covers formatting, Markdown lint, documentation link/diagram
checks, and the Node test suites. `npm run qa:elixir` checks formatting,
compilation, and the standalone Elixir scripts. See
[CONTRIBUTING.md](CONTRIBUTING.md) for the full quality setup.

## 2. Make it yours: the hardcoded identity

> **Important.** The scripts are currently configured for one operator,
> one Linear team/project, and one GitHub repository. They do **not**
> read this identity from environment variables yet. To use your own
> board, update the constants below and re-run the tests. Treat this as
> configuration work, not a drop-in setup.

| Constant                                            | Where                                                                                                            | What to change                                                             |
| --------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| `PROJECT_SLUG`, `PROJECT_ID`, `TEAM_ID`, `OWNER_ID` | `scripts/factory-preflight.mjs`                                                                                  | Your Linear project's slug ID, project ID, team ID, and your user ID.      |
| `repo` (`owner/repository`) and `issue_url` prefix  | `scripts/factory_queue.exs`, `scripts/factory_run.exs`, `scripts/factory_cleanup.exs`, `scripts/review-loop.mjs` | Your target GitHub repository and your Linear workspace slug.              |
| Issue key pattern (`AS-…`) and issue URL regex      | `scripts/factory-preflight.mjs`, `scripts/factory_run.exs`                                                       | Your team's issue-key prefix (e.g. `TEAM-123`).                            |
| Merged-by owner check                               | `scripts/factory-preflight.mjs` (`verifyCleanup`)                                                                | Your GitHub user ID and login, if you rely on the solo-merge cleanup path. |
| `service.json` and LaunchAgent label                | `docs/FACTORY-SERVICE.md`                                                                                        | Absolute paths and a label under your account.                             |

Find Linear IDs from your workspace: the project slug ID is the segment
after the project name in its URL, and user/team/project IDs can be
fetched with a personal API key against `https://api.linear.app/graphql`.
Then run `npm test` and `npm run qa:elixir` — the fixtures encode the
same identity, so update them together with the constants:
`scripts/factory-preflight.test.mjs`, `scripts/review-loop.test.mjs`,
and `scripts/factory_cleanup_test.exs` (plus the other `*_test.exs`
files that embed the repository or owner IDs).

Until that work is done, this repository only dispatches issues in the
original owner's project. Forking the code alone does not re-target it.

## 3. Prepare the patched Symphony checkout

Keep the upstream checkout separate from the factory checkout:

```sh
git clone https://github.com/openai/symphony.git software-factory-symphony
cd software-factory-symphony
git checkout be10a1b79df723d6d7612b5651c8522704dafb2e
git apply /path/to/software-factory/eval/symphony-single-issue.patch
cd elixir
mise install
mise exec -- mix setup
mise exec -- mix test test/symphony_elixir/factory_evaluation_test.exs
```

The pin and patch are part of the runtime contract: the service refuses
to promote a release whose Symphony pin or patch does not match.

## 4. Credentials and the worker profile

```sh
export LINEAR_API_KEY='<your-linear-api-key>'
export CODEX_HOME="$HOME/.software-factory/codex"   # optional: this is the default when unset
gh auth status
```

- Create the dedicated `CODEX_HOME` directory, then authenticate Codex
  inside it (`CODEX_HOME=… codex login`), and keep it free of publishing
  credentials and external tools. The worker starts with Linear
  credentials removed.
- Keep the key file private (mode `600`), for example
  `~/.software-factory/linear-key`, and export it into the shell
  that runs the factory commands. The scripts read `LINEAR_API_KEY`
  from the environment only; a stored file is not picked up
  automatically.
- For queue/service runs the key needs read **and** write access to the
  team. Optionally keep a separate writer key in the macOS login
  Keychain as `software-factory-linear-write` (account: your macOS short
  username); the controller prefers it when present. Check availability
  with `node scripts/factory-preflight.mjs --require-writer`.
- Never put API keys in the repository, a run root, or an issue.

## 5. Tag a ticket for an agent

An issue is dispatchable only when **all** of these hold at dispatch time
(the controller re-checks them; a stale ticket will be skipped):

1. State is **Todo** (the patched Symphony adapter also accepts a
   claimed queue issue in **In Progress** — see
   `docs/AS-56-PREFLIGHT.md`).
2. Assigned to the **operator** (the configured owner ID).
3. In the configured **project and team**.
4. Carries the opt-in label:
   - `factory-run` — picked up automatically by the queue/service.
   - `factory-eval` — selected individually for a manual run.
5. Has a description with an **Acceptance criteria** heading, at most
   **8,000 bytes** (queue mode).
6. Has no unresolved blockers: every blocking relation must be in a
   terminal state (Done, Canceled, Duplicate).

Use a bounded, checkable description, for example:

```md
## Summary

One paragraph: what should change and why.

## Acceptance criteria

- [ ] The named behaviour works for the described input.
- [ ] The relevant test suite passes (`npm run qa`).
- [ ] No change to unrelated modules.

## Notes

Links, constraints, and anything the worker must not do.
```

Then set the state to **Todo**, assign the operator, add the label, and
resolve blockers. `Backlog` is never dispatchable, however ready it looks.
Full transition rules (Todo → In Progress → In Review → Done, rework,
deferral) are in [docs/WORKFLOW.md](docs/WORKFLOW.md).

Check eligibility before dispatching:

```sh
node scripts/factory-preflight.mjs '<issue-uuid>'            # manual (factory-eval)
node scripts/factory-preflight.mjs --queue-mode '<issue-uuid>'  # queue (factory-run)
```

Exit `0` = eligible at that moment, `1` = ineligible, `2` = check could
not complete. Eligibility is point-in-time; dispatch re-validates.

## 6a. Run one selected issue manually

Prepare a fresh scratch checkout from the target repository (the path
must not already exist), then run the patched evaluation:

```sh
elixir scripts/prepare_factory_run.exs --repo '<owner/repository>' --base main \
  --issue-id '<issue-uuid>' --scratch /absolute/path/to/new-scratch

bash scripts/run-symphony-eval.sh /path/to/software-factory-symphony /path/to/new-scratch \
  /path/to/new-run-root '<issue-uuid>' \
  --i-understand-that-this-will-be-running-without-the-usual-guardrails
```

Or drive the whole lifecycle through the coordinator (preparation,
worker, snapshot, commit, publish plan):

```sh
elixir scripts/factory_run.exs start --repo '<owner/repository>' --base main \
  --issue-id '<issue-uuid>' --issue-url '<linear-issue-url>' \
  --upstream /path/to/software-factory-symphony --root /path/to/new-run --timeout 900
```

The run root and worker workspace may contain sensitive data. If a run
fails or times out, confirm controller and worker processes have stopped
before any recovery; never delete the attempt marker or blindly retry.
Details and claim reconciliation: [docs/AS-56-PREFLIGHT.md](docs/AS-56-PREFLIGHT.md).

## 6b. Automatic pickup (queue)

With a read/write `LINEAR_API_KEY` and the patched Symphony checkout:

```sh
elixir scripts/factory_queue.exs dry-run
elixir scripts/factory_queue.exs run-once /path/to/software-factory-symphony
elixir scripts/factory_queue.exs watch /path/to/software-factory-symphony
```

`dry-run` lists the next candidate and the reasons other issues are
skipped. Selection is by priority, then oldest creation, then UUID.
Each dispatch starts from the current `origin/main` and rechecks
eligibility. `watch` polls every 60 seconds. One active dispatch is
allowed per macOS account/home.

## 6c. Run it as a login service

Install the LaunchAgent and supervisor, write a private `service.json`
(absolute paths, mode `600`), and start paused:

```sh
service="$HOME/Library/Application Support/SoftwareFactory/service"
install -d -m 700 "$service" "$service/bin"
install -m 700 scripts/factory_service.sh "$service/bin/factory_service.sh"
install -m 600 scripts/factory_service.exs "$service/bin/factory_service.exs"
"$service/bin/factory_service.sh" pause
"$service/bin/factory_service.sh" update
"$service/bin/factory_service.sh" status
```

Then install the plist from
[docs/FACTORY-SERVICE.md](docs/FACTORY-SERVICE.md), load it, and
`resume`. The service polls roughly every minute, only promotes a
release whose main SHA matches a merged PR with passing required CI,
and keeps the previous release if a candidate fails validation.
Operate with `status`, `pause`, `resume`, `update`, and `rollback`.

## 7. Review and publish the result

1. When a run prints `ready_for_review`, review the worker's diff and
   test evidence in its run root. Workers leave changes uncommitted.
2. Preview and commit only the reviewed snapshot:

   ```sh
   elixir scripts/factory_run.exs snapshot --root /path/to/new-run
   elixir scripts/factory_run.exs commit --root /path/to/new-run \
     --snapshot-sha '<reviewed-sha256>' --message '<type>: <description>'
   elixir scripts/factory_run.exs plan --root /path/to/new-run --evidence '<evidence>'
   ```

3. Publish only after explicit approval of the plan:

   ```sh
   elixir scripts/factory_run.exs publish --root /path/to/new-run \
     --approve '<approval-sha256>'
   ```

   This pushes the reviewed commit and opens a **draft** PR. CI and
   human review are separate gates; drafts stay In Progress until an
   independent review passes and required checks are green, then
   `factory_run.exs sync-review` promotes the draft and moves the issue
   to In Review. An observed approved merge is what moves it to Done.

4. A confirmed worker blocker is recorded on the run; resolve it on the
   host, then use `factory_run.exs resolve --root … --evidence '…'`
   before continuing. Do not retry an uncertain attempt before
   reconciling it.

The step-by-step gates are in [docs/INDEPENDENT-REVIEW.md](docs/INDEPENDENT-REVIEW.md)
and [docs/WORKFLOW.md](docs/WORKFLOW.md). Cleanup of merged runs is
preview-first and opt-in: see
[docs/FACTORY-SERVICE.md#completed-queue-runs](docs/FACTORY-SERVICE.md#completed-queue-runs).

## Repository layout

```text
docs/        Architecture, plan, workflow gates, runbooks, decisions
eval/        Single-issue Symphony adapter patch (applied to upstream)
scripts/     Preflight, queue, run coordinator, publisher, service, checks
console/     Read-only Phoenix/LiveView operator console foundation
ui/          Console assets and related workspace material
```

## Further reading

- [Architecture and run lifecycle](docs/ARCHITECTURE.md)
- [Phased delivery plan](docs/PLAN.md)
- [Evaluation runbook](docs/AS-56-PREFLIGHT.md)
- [Factory service](docs/FACTORY-SERVICE.md)
- [Operator console plan](docs/OPERATOR-CONSOLE-PLAN.md)
- [Local console setup](console/README.md)
- [Contributing](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) (operator
  policy for this instance)

## References

- [Symphony specification](https://github.com/openai/symphony/blob/main/SPEC.md)
  and [Elixir implementation](https://github.com/openai/symphony/tree/main/elixir)
- [Phoenix releases](https://phoenix.hexdocs.pm/releases.html) and
  [LiveView](https://phoenix-live-view.hexdocs.pm/welcome.html)
- [Charm Bubble Tea](https://charmbracelet/bubbletea)

This project is licensed under [Apache-2.0](LICENSE). The Symphony
evaluation patch contains upstream code context; see [NOTICE](NOTICE)
for the pinned source and attribution. The full upstream checkout
remains separate.
