# ADR 0001: separate factory coordination, execution, and interfaces

Date: 2026-11-02; revised 2026-11-03

Status: proposed baseline; evaluate in Phase 1 before committing to an implementation strategy.

## Context

The owner wants a usable software factory first, then deeper understanding and contributions to agent projects. Priorities include native macOS operation first, Linux portability later, a path to Kubernetes, performance appropriate to orchestration, minimal JavaScript authoring, and learning protocols when their benefits justify them.

The initial outcome is one eligible Linear issue reaching a reviewable GitHub draft PR with passing checks. Existing Symphony provides a candidate Elixir implementation and a language-independent spec. A new Go orchestrator would require rebuilding scheduling and lifecycle behavior before it can be useful.

## Proposed decisions

1. Evaluate pinned upstream Symphony natively on the current Mac first. Linux/Kubernetes portability is deferred until later. This repository initially owns the plan, decisions, and evaluation context; do not vendor upstream code or silently treat an unpinned checkout as our implementation.
2. Use Elixir/OTP as the proposed controller and Phoenix/LiveView for browser controls. A supervisor restarts processes; application records and reconciliation recover business work.
3. Treat a worker as an execution responsibility. It can start as a local child process on the evaluation host. A separate service and worker language are later choices, not prerequisites.
4. Integrate Codex through its native protocol first. Introduce a small harness boundary around real operations; preserve provider-specific events and capabilities instead of inventing a universal agent API upfront.
5. Reserve Go/Charm for an optional client. Both terminal and browser interfaces use the controller's authoritative domain operations. A Go runner may be considered later if remote-worker requirements justify it.
6. Start a new external API with HTTP/JSON and event streaming when needed. gRPC is an evaluation candidate at a genuine controller/remote-worker boundary. Keep network messages separate from harness-native stdio/HTTP protocols.
7. Begin with one controller and one invocation at a time. Scaling workers and replicating controllers are different design problems; clustering a VM or increasing replica count does not prevent duplicate issue claims.
8. Version a compact Linear workflow in AGENTS.md; assign all factory issues to Austin. Fetch mutable issue/PR facts at decision points, not the whole workspace repeatedly. Enforce transitions in the future controller rather than relying only on prompt text.
9. Install repository quality hooks and CI before runtime evaluation. Add language-specific checks when actual Elixir/Go code exists.
10. Start with human review and required CI. Automatic merging is a future policy requiring separate explicit authorization.

## Alternatives

| Alternative                       | Benefit                                                  | Reason to defer or revisit                                                                       |
| --------------------------------- | -------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| All-Go factory                    | Familiar executable deployment and a unified Go codebase | Reimplements an available baseline before evaluation proves the need                             |
| All-Elixir including terminal UI  | One implementation language                              | A Go client can use Charm without moving orchestration into Go                                   |
| gRPC on every boundary            | Shared schemas and generated APIs                        | Adds generation/deployment work even where native protocols or direct function calls already fit |
| Kubernetes from the first run     | Exercises desired infrastructure early                   | Adds another failure/recovery layer before establishing the issue-to-PR baseline                 |
| Multi-harness support immediately | Model/tool flexibility                                   | Defers proving a useful vertical slice and risks a speculative common API                        |

## Open decisions and evidence required

- **Reuse/adapt/build:** the Phase 1 report must identify concrete upstream gaps and maintenance cost.
- **Persistence:** required restart behavior and host topology determine SQLite versus PostgreSQL or another choice. Existing upstream in-memory state is not durable attempt history.
- **Isolation:** document the actual OS/container/VM boundary. A worktree and a BEAM process are not security sandboxes.
- **Worker lifetime:** compare a per-attempt job with a long-running worker only after remote execution is needed.
- **gRPC:** validate Go/Elixir interoperation and versioned message compatibility with the actual run protocol; compare against HTTP/event streaming.
- **Publication and licensing:** Apache-2.0 was selected for this repository; retain applicable upstream notices before distribution. See [NOTICE](../../NOTICE).

## Consequences

This approach can produce useful evidence without writing a new orchestrator first. It introduces a second language only when the Go client becomes useful. Keeping durable state and policy in one service gives later clients a stable boundary, but requires explicit schema/API evolution and failure semantics as remote execution arrives.

## References

- [Symphony spec](https://github.com/openai/symphony/blob/main/SPEC.md) and [implementation guide](https://github.com/openai/symphony/blob/main/elixir/README.md)
- [Codex App Server](https://learn.chatgpt.com/docs/app-server)
- [Phoenix LiveView](https://phoenix-live-view.hexdocs.pm/welcome.html)
- [Charm Bubble Tea](https://github.com/charmbracelet/bubbletea)
- [gRPC concepts](https://grpc.io/docs/what-is-grpc/core-concepts/)
- [Kubernetes Job lifecycle](https://kubernetes.io/docs/concepts/workloads/controllers/job/)
