# Agent instructions

Start a new session with `G'day Govna!`. Apply `/Users/austinsonderman/AGENTS.md` when present. Keep this file compact; it is the always-loaded policy.

## Load context by task

- Read [README.md](README.md) for daily operation and [docs/PLAN.md](docs/PLAN.md) for current status. Setup is in [docs/SETUP.md](docs/SETUP.md).
- Planning/runtime work: read only the current phase of [docs/PLAN.md](docs/PLAN.md), then relevant sections of [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
- Tracker operations: load [docs/WORKFLOW.md](docs/WORKFLOW.md) for transition gates and refresh rules.
- Repository checks/delivery: use [CONTRIBUTING.md](CONTRIBUTING.md).
- Architecture changes: consult [ADR 0001](docs/decisions/0001-factory-boundaries.md).
- Do not load future phases, full backlogs, large threads, or whole tool catalogs without a task-specific need.

## Compact Linear workflow

- Scope: team `AS`, project `Software Factory` (`eb5a33c5-cf4e-4c51-8c61-fe60d117b537`).
- Owner: Austin Sonderman (`5d1cde63-c19f-4de7-b168-031ea547bee4`). Assign every factory issue to this ID; caller-relative `me` may resolve to a bot. Do not reassign unrelated workspace issues.
- Normal: `Backlog -> Todo -> In Progress -> In Review -> Done`.
- Rework: `In Review -> In Progress`. Requeue: `In Progress -> Todo` for an unpublished run, on `factory retry` or after a cloud usage limit stopped the run cleanly (untouched workspace, or any partial work when a local fallback is set). Defer: `Todo | In Progress | In Review -> Backlog` on Austin's instruction, after execution stops/reconciles.
- Austin may choose `Canceled` or `Duplicate`; stop/reconcile execution first. Never automatically reopen terminal issues. There is no `Analysis` or `Blocked` status.
- Dispatch only explicitly selected/opted-in, unblocked `Todo` issues in this project assigned to Austin, with acceptance criteria and an exclusive run claim.
- `In Review` requires a linked non-draft PR, an independent pass on the current base and head, evidence, and passing required checks. `Done` requires an observed approved merge. A finished agent turn, commit, or opened PR alone is insufficient.
- Cache static policy and status IDs per session. Refresh the selected issue's state, owner, blockers, and readiness before dispatch/mutation; verify relevant PR/CI evidence and the mutation result. Refresh mappings on mismatch; never guess a transition.

The local controller enforces owner and status checks for queue claims, requeues, and review synchronization. Operators handle the remaining transitions.

## Scope and engineering

The factory runs natively on this Mac as a LaunchAgent service. One Elixir controller dispatches `factory-run` issues in this repository through pinned, patched Symphony and Codex, or opt-in Grok ([ADR 0009](docs/decisions/0009-grok-adapter.md)). `model-grok` and `model-codex` pick a harness; other `model-` labels select a local Ollama model. An optional local fallback covers exhausted cloud usage ([ADR 0008](docs/decisions/0008-local-fallback.md)); nothing else switches models automatically. `factory` is the operator command. Opt-in unattended delivery ([ADR 0007](docs/decisions/0007-unattended-delivery.md)) commits, opens a draft PR, and runs independent review with up to three rounds of [automatic repair](docs/decisions/0010-automatic-repair.md) and one Backlog follow-up issue; merging stays manual. Container dispatch is disabled. Linux/Kubernetes, Go/Charm controls, gRPC, and further harnesses are later gated work.

- Prefer upstream reuse until evidence justifies custom code. A worker starts as an execution role, not a new microservice.
- The controller owns eligibility, policy, claims, retries, and authoritative state. Clients request operations; harness adapters translate native protocols.
- A workspace or BEAM process is not a security sandbox. Document actual macOS sandbox, approvals, credential access, and network behavior before a live run. ADR 0007 records the current worker boundary.
- Keep credentials, agent workspaces, and raw logs out of Git. Never bake personal auth files into images.
- Reconcile uncertain attempts before retrying external actions. Transport reconnects do not prove recovery or exactly-once execution.

## Checks and delivery

- Setup: `npm ci --ignore-scripts`, then `pre-commit install`. Node runs development checks and the controller's preflight, screening, and review scripts.
- Before commit: `pre-commit run --all-files` (includes `npm run qa`, staged Gitleaks, and actionlint). CI also runs `pre-commit run gitleaks-history --hook-stage manual --all-files` against full reachable history. Run `npm run qa:elixir` for Elixir changes. Add Go checks when Go code exists.
- Start from a freshly fetched approved remote base and use the Linear issue branch. Concurrent agents use isolated worktrees; do not delegate without authorization. The run coordinator records the remote base and creates a separate scratch checkout before the worker branch.
- Commit format: `<type>: <description>`; types: feat, fix, chore, docs, style, refactor, perf, test.
- Confirm before force-pushing or other destructive Git operations. Required CI and review precede merge; automatic merging needs a separate explicit policy and authorization.
- Keep README, CONTRIBUTING, AGENTS, plan gates, and decisions consistent. Verify before claiming completion; distinguish local/CI checks, parse/visual checks, and policy/runtime enforcement.
