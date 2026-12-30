# Architecture and run lifecycle

Status: design baseline. These diagrams show the intended boundaries. The implemented controller is a set of Elixir and Node scripts with file-based state, described in the [service guide](FACTORY-SERVICE.md) and [ADR 0007](decisions/0007-unattended-delivery.md). See [the phased plan](PLAN.md) for current status and [ADR 0001](decisions/0001-factory-boundaries.md).

The proposed boundary for delegated agent actions and credential brokering is described in [ADR 0002](decisions/0002-agent-authorization.md).

## Ownership

| Component        | Owns                                                                                   | Boundary                                                    |
| ---------------- | -------------------------------------------------------------------------------------- | ----------------------------------------------------------- |
| Controller       | Eligibility, run/attempt identity, claims, reconciliation, retry policy, human handoff | Authoritative coordination; one active controller initially |
| Execution runner | Workspace preparation, process lifetime, heartbeat, cancellation, evidence collection  | Runs on the evaluation host initially; remote later         |
| Harness adapter  | Native session/protocol translation and preservation of harness events                 | Codex first; no speculative multi-provider framework        |
| Harness          | Coding conversation, model requests, tools, candidate changes                          | Uses only the environment and tools assigned to its run     |
| Browser and CLI  | Display state and request explicit actions                                             | Share controller operations; no direct database writes      |
| GitHub/CI        | PR record, required checks, review and merge enforcement                               | Evidence is reconciled into the run state                   |

## Phase 1: initial deployment

This is the first evaluation layout, not an implemented deployment. The current Mac runs the upstream controller and a Codex child process natively. A dedicated scratch workspace separates the selected repository from other projects. It does not create an OS security boundary; record the actual Codex sandbox, approvals, credentials, and filesystem access. No Linux server or VM is required.

Use the pinned upstream dashboard/API and its actual lifecycle first. Tracker/PR mutations follow the configured workflow and actor credentials; permission to plan is not permission to push. Preserve human confirmation until the sandbox workflow is explicitly authorized. Logs are sanitized and retained in the evaluation report before cleaning up the scratch workspace.

```mermaid
flowchart LR
    Operator["Operator"]
    Linear["Linear: one selected issue"]
    GitHub["GitHub: sandbox repo, draft PR, CI"]
    Models["Model provider"]
    subgraph Mac["Phase 1: local macOS evaluation host"]
        Controller["Pinned Symphony controller"]
        Workspace["Per-issue workspace"]
        Codex["Codex App Server child process"]
        Evidence["Sanitized logs and evaluation evidence"]
        Controller -->|"prepare and invoke"| Codex
        Codex -->|"edit and run tests"| Workspace
        Codex -->|"native events"| Controller
        Controller --> Evidence
    end
    Operator -->|"configure and observe"| Controller
    Controller -->|"poll eligible work"| Linear
    Codex -->|"authorized workflow actions"| Linear
    Codex -->|"authorized push and PR handoff"| GitHub
    Codex -->|"inference requests"| Models
    GitHub -->|"CI and review evidence"| Operator
```

## Later target: service and remote worker boundaries

This is a future boundary map, not a list of services to build now. The API, LiveView, and controller can be modules within one Elixir application. The runner is an execution role and initially needs no independently deployed daemon. A worker can later be a persistent runner, a per-attempt Kubernetes Job, or a managed execution adapter.

Go is proposed for the optional CLI/TUI. A worker language has not been selected. Linux and Kubernetes remain later execution targets. The controller/worker protocol is ours; the runner/harness protocol remains Codex App Server, OpenCode HTTP, pi RPC, or the chosen harness interface. Normalize only the operations the current slice requires and retain native event details.

Use HTTP/JSON and a one-way event stream for initial client access. The browser uses LiveView directly. Evaluate gRPC when remote assignments, heartbeats, events, and cancellation make a versioned streaming contract useful. Build/test/model execution stays on the execution side or provider endpoint; controller CPU use is measured separately.

```mermaid
flowchart LR
    CLI["Optional Go CLI / Charm TUI"]
    Browser["Browser"]
    Linear["Linear"]
    GitHub["GitHub and CI"]
    Models["Hosted or local model endpoint"]
    subgraph Service["Proposed Elixir/Phoenix service"]
        API["HTTP API and event stream"]
        Web["Phoenix LiveView"]
        Controller["Eligibility, policy, claims, reconciliation"]
        Store[("Durable runs, attempts, events")]
        API --> Controller
        Web --> Controller
        Controller <--> Store
    end
    subgraph Execution["Later remote Linux execution boundary"]
        Runner["Runner: assignment, heartbeat, cancellation"]
        Harness["One selected harness through native adapter"]
        Tools["Repository, shell, build and test tools"]
        Runner --> Harness
        Harness --> Tools
    end
    CLI <-->|"HTTP/JSON plus events initially"| API
    Browser <--> Web
    Controller -->|"poll and reconcile"| Linear
    Controller <-->|"worker contract; evaluate gRPC"| Runner
    Harness -->|"model requests"| Models
    Runner -->|"authorized workflow actions"| GitHub
    Runner -->|"authorized tracker actions"| Linear
    GitHub -->|"CI and review status"| Controller
```

## Proposed run lifecycle

These are proposed business states for a later reliable service, not a claim about upstream Symphony state names. Phase 1 observes the actual upstream behavior and identifies gaps before implementing them.

The initial success handoff is `AwaitingReview`. `Completed` means an approved merge was observed; agents do not perform a merge in the initial workflow. Linear issue states and internal run states need an explicit mapping; do not overwrite team workflows to match this diagram.

The diagram emphasizes common paths. Cancellation and eligibility checks apply to all nonterminal states. Setup/validation timeouts, unresolved approvals, lease expiry, and exhausted retries must be classified explicitly during implementation; a lost connection alone does not prove a process stopped.

```mermaid
stateDiagram-v2
    [*] --> Eligible
    Eligible --> Claimed: eligibility and capacity checked
    Claimed --> Preparing: create attempt and workspace
    Preparing --> Running: harness started
    Running --> Validating: candidate change ready
    Validating --> Running: bounded repair
    Validating --> AwaitingReview: draft PR and required checks pass
    AwaitingReview --> Running: explicit rework request
    AwaitingReview --> Completed: approved merge observed
    Preparing --> RetryWait: retryable setup failure
    Running --> Reconciling: worker lost or controller restarted
    Validating --> Reconciling: outcome uncertain
    Claimed --> Reconciling: stale claim found
    Reconciling --> Running: same attempt proven alive
    Reconciling --> AwaitingReview: handoff already exists
    Reconciling --> RetryWait: old attempt stopped or fenced
    RetryWait --> Claimed: backoff and eligibility checked
    Running --> Blocked: input or approval needed
    Blocked --> Reconciling: explicit resolution
    Running --> Canceling: issue ineligible or operator cancels
    Canceling --> Canceled: execution termination confirmed
    Canceling --> Reconciling: termination uncertain
    Preparing --> Failed: terminal failure or budget exhausted
    Running --> Failed: terminal failure or budget exhausted
    Validating --> Failed: terminal failure or budget exhausted
    Completed --> [*]
    Canceled --> [*]
    Failed --> [*]
```

## Contracts and recovery invariants

1. **Run and attempt identities differ.** An issue can have multiple runs over its lifetime; a run can have multiple execution attempts. Record the issue ID, repository, base revision, run ID, attempt ID, and native session ID when available.
2. **A request starts durable work.** Starting a run returns its identity after admission is recorded. Watching progress is separate. Closing a CLI stream does not cancel work; cancellation is an explicit domain action.
3. **Reconcile before retrying.** Inspect the existing attempt, workspace, tracker, and PR before creating replacements. Use stable external-action keys/branch identifiers to discover completed effects after a timeout.
4. **An expired lease is uncertainty.** In a remote design, a lease is a time-limited ownership claim. A late worker may still be running after it expires. Stop it or fence its ability to publish before authorizing a replacement. A heartbeat and a gRPC reconnect are not exactly-once guarantees.
5. **Events need replay rules.** Give retained events a run-scoped sequence/cursor, define retention and gap behavior, and support reconnecting clients. Keep raw harness events available for diagnosis alongside normalized events. A slow or disconnected UI must not indefinitely block execution.
6. **Cancellation requires confirmation.** Request termination, observe child processes/container state, then record cancellation. Unconfirmed termination returns to reconciliation. Clean up only the execution-owned workspace after evidence is retained.
7. **Limits are explicit.** Concurrency, total run deadline, retry/repair caps, storage retention, and usage/cost enforcement must have documented owners and behavior. A harness silence timeout is different from an overall run deadline.
8. **Replica count is not ownership.** Distributed BEAM connectivity or Kubernetes scheduling does not coordinate issue claims. A future multi-controller design needs durable atomic claims and fencing; it is outside the first slice.

## Trust and authorization

The first evaluation uses one allowlisted scratch repository and a selected issue on the current Mac. Document actual filesystem access, outbound network behavior, credential scope, and child-process inheritance before running it. Keep credentials host-side where supported and never bake personal authentication into images.

A separate agent workspace and a BEAM process are not security sandboxes. Agent-visible content and tool results can be untrusted. Runtime boundaries and permitted external actions must be explicit. Required CI and human review remain GitHub-enforced gates.

## Sources and interpretation

- [Symphony specification](https://github.com/openai/symphony/blob/main/SPEC.md): upstream coordination/workflow contract; it does not mandate a persistent scheduler database.
- [Symphony implementation guide](https://github.com/openai/symphony/blob/main/elixir/README.md): evaluation baseline, existing dashboard, and runtime behavior.
- [Codex App Server](https://learn.chatgpt.com/docs/app-server): the first native harness integration.
- [gRPC concepts](https://grpc.io/docs/what-is-grpc/core-concepts/): candidate remote-worker transport; its RPC lifecycle does not replace durable work records.
- [Kubernetes Jobs](https://kubernetes.io/docs/concepts/workloads/controllers/job/): candidate execution lifecycle; jobs can run a program more than once.

The durable state, leases, event cursors, and remote runner shown here are our proposed design requirements. Phase 1 must establish which upstream behavior already satisfies them and which requirements need changes.
