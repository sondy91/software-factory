# Phased delivery plan

The later local personal-automation privacy boundary is proposed in [ADR 0003](decisions/0003-local-privacy-boundary.md); it is not part of the current evaluation's implemented protections.

Prepared 2026-11-02; revised 2026-11-03 for local macOS evaluation and workflow guardrails. Working name: Software Factory.

## Objective

Operate a personal factory that takes explicitly eligible Linear work through implementation and validation to a reviewable GitHub PR. Learn the system by operating and extending it, with Elixir/Phoenix as the proposed service stack and Go/Charm as an optional client.

The current implementation scope is Phase 0. Later phases describe gated outcomes; they are not a commitment to implement every component now. There are no calendar estimates yet. Linear owns status and priority; this document owns delivery gates and scope.

## Phase overview

| Phase                    | Outcome and exit gate                                                                                                                                                | Learning focus                                          |
| ------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| 0 — Foundation           | Repository, diagrams, compact owner/workflow policy, quality hooks/CI, and first evaluation issue are verified and presented for review.                             | Responsibilities, boundaries, and observable acceptance |
| 1 — One issue to a PR    | Pinned Symphony on macOS delivers one draft PR with passing required checks, measured behavior, and a reuse/adapt/build decision.                                    | Agent protocols, workspaces, process supervision        |
| 2 — Reliable service     | Selected Elixir approach can recover interrupted work with auditable attempts and no duplicate externally visible action in the tested failure cases.                | Durable state, reconciliation, idempotency, timeouts    |
| 3 — Operator controls    | Minimal API and optional Go client expose status, logs, and explicit controls consistently with the browser interface. Charm TUI follows demonstrated need.          | API contracts, event cursors, client/service boundaries |
| 4 — Remote execution     | One genuinely remote Linux worker completes a run; compare HTTP/event streaming and gRPC against the actual lifecycle requirements. Prove cancellation and recovery. | Leases, heartbeats, network failures, schema evolution  |
| 5 — Review and expansion | Independent review and CI repair loops meet a bounded policy; add another harness or repository only when justified.                                                 | Evaluation quality, adapter design, policy enforcement  |

## Phase 0 — current planning work

Tracked by [AS-55](https://linear.app/austins-personal-workspace/issue/AS-55/define-the-software-factory-architecture-and-phased-delivery-plan).

- [x] Initialize a fresh local Git repository and use the issue's branch.
- [x] Document initial and future architecture, lifecycle, and recovery boundaries.
- [x] Record proposed choices and decisions that remain open.
- [x] Create the Linear project and first runtime milestone; log durable context in Obsidian.
- [x] Finish documentation checks and prepare the planning foundation for commit.
- [ ] Review the design through the planning PR tracked by AS-55. Private GitHub publication was authorized on 2026-11-02.

Team AS has no configured cycles. AS-55 and AS-56 have Medium priority; cycle assignment remains open. The CLI's configured vault name differs from the global default: the registered `Austin's Obsidian Vault` contains the existing project hub.

Exit: the user can inspect the design and understand what is proposed, what is deferred, and what the first run must prove. Phase 0 includes development-only guardrails and does not claim a runnable factory or authorize executing real work.

Foundation verification is reproducible with `npm run qa` and `pre-commit run --all-files`. These check formatting, Markdown lint, local links, Mermaid source consistency/syntax, and meaningful negative cases for the documentation checker. Visual diagram layout and application runtime behavior require separate evidence. CI must pass after publication before merge.

## Phase 1 — first runtime milestone

Tracked by [AS-56](https://linear.app/austins-personal-workspace/issue/AS-56/evaluate-pinned-symphony-on-macos-with-one-issue-to-pr-run), blocked by review of AS-55.

### Entry

- Planning direction reviewed; sandbox repository and a bounded test issue selected.
- Local macOS evaluation selected: use a dedicated scratch repository/workspace on the current Mac. Run the upstream controller and agent natively; inventory actual sandbox/approval behavior. No Linux server, VM, or Kubernetes cluster is required.
- Confirm how the user's push rule applies to this evaluation. A reviewable PR requires a push; request explicit authorization for the particular sandbox workflow before that external write.

### Quality gate before agent execution

Install and run the committed pre-commit checks and require `Repository quality` CI to pass. The guardrails cover repository content today; introduce Elixir formatting, compiler warnings, lint, and focused tests when Elixir code arrives, and `gofmt`, `go vet`, and focused tests when Go code arrives. Do not add empty language projects to claim those checks run already. The future runner must enforce owner/dispatch/transition gates; AGENTS.md is guidance, not executable enforcement.

### Evaluation checklist

1. Pin an upstream Symphony commit and record its license/notice requirements and dependencies. Keep upstream checkout outside this repo initially. Record the pin and reproducible commands in the evaluation report.
2. Read the pinned `WORKFLOW.md`, hooks, approval/sandbox settings, tracker states, and PR/merge behavior. Apply [our compact Linear workflow](WORKFLOW.md), assign all factory issues to Austin, and confirm only opted-in unblocked `Todo` issues dispatch. Adapt the sandbox workflow to stop at human review and use only its selected repository/issues.
3. Record macOS version/CPU architecture, Elixir/OTP/Codex versions, credentials sources, and filesystem/network boundaries without logging secrets. Set explicit concurrency, run deadline, and cost/usage limits supported by the chosen harness; document enforcement gaps.
4. Run one controller and one Codex invocation against the selected issue. Capture a stable run/attempt identity, native events, sanitized logs, changes, test output, and PR/CI links.
5. Observe wall-clock time, controller resource use, and execution-host resource use separately. Distinguish orchestration overhead from model, install, build, and test time.
6. Interrupt/restart the controller during a controlled attempt. Record surviving subprocesses, workspace state, tracker state, and whether side effects repeat. Reconcile before dispatching again.
7. Produce an evidence report and ADR choosing upstream reuse, an adaptation, or a custom Elixir implementation. Describe exactly which observed gap warrants custom code.

### Exit

- A linked draft PR has passing required CI and enough evidence for human review; no merge occurs.
- Another session can reproduce the setup from the recorded revision and instructions.
- Restart behavior and failure limitations are documented; no exactly-once guarantee is inferred from one successful run.
- The reuse/adapt/build decision and the next smallest implementation issue are ready for review.

Stop here before Phase 2. Failed gates produce a focused follow-up issue rather than automatically expanding scope.

## Later phase boundaries

Phase 2 chooses persistent storage based on demonstrated requirements. SQLite is a single-host candidate; PostgreSQL is a candidate for shared durable state. Do not place a SQLite database on a shared volume and assume it enables safe controller replicas. Record transaction boundaries, reconciliation, externally visible action keys, and recovery tests in the storage ADR.

Phase 3 starts with status and logs. API commands and the web UI call the same domain operations. The Go client does not directly edit the run database. Add Bubble Tea/Bubbles/Lip Gloss when interactive operations improve the workflow; retain scriptable commands and machine-readable output.

Phase 4 begins with one controller and one remote runner. A Kubernetes Job per attempt is a candidate execution backend, not an initial deployment requirement. gRPC adoption requires a short ADR and evidence on cross-language code generation, event streaming, deadlines, cancellation, reconnection/replay, and deployment complexity. Decide separately whether multiple controllers are needed; this requires ownership/fencing design.

Container spike (2026-12-22, pulled forward from Phase 4): Codex in a container with `danger-full-access` commits and pushes, where host `workspace-write` cannot. See [spike/container/README.md](../spike/container/README.md) and [ADR 0006](decisions/0006-worker-draft-publication.md). The spike does not prove egress control, scoped credentials, or a full container dispatch.

Phase 5 adds bounded review/repair behavior before broader autonomy. Human review is the default. Any automatic merge policy requires separate explicit approval, GitHub-enforced checks and review rules, and evidence from the earlier phases. OpenCode, pi, OpenHands, multiple repositories, learning systems, and proactive task creation remain optional extensions.

## Non-goals for the first working version

No distributed scheduler, multiple active controllers, general workflow engine, Kubernetes operator, agent marketplace, custom model inference, automatic merging, or multi-harness abstraction framework. Do not create future-phase code directories or empty services to imply these already exist.
