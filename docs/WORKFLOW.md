# Linear workflow and context policy

The short operational policy lives in [AGENTS.md](../AGENTS.md). Load this document when changing tracker state, configuring dispatch, or revising the policy. It explains the gates without requiring a model to rediscover the whole workspace.

## Scope and owner

Use team `AS` and the Software Factory project (`eb5a33c5-cf4e-4c51-8c61-fe60d117b537`). Assign every issue created or operated by this factory to Austin Sonderman (`5d1cde63-c19f-4de7-b168-031ea547bee4`). Use the stable owner ID rather than caller-relative `me` in automation. This policy does not authorize bulk reassignment outside the project.

The existing Linear status names are `Backlog`, `Todo`, `In Progress`, `In Review`, `Done`, `Canceled`, and `Duplicate`. There is no `Analysis` or `Blocked` state. Analysis is a task activity or checklist, and a blocked run is recorded as a blocker/condition while the issue retains its appropriate existing state. Introduce another status only if Austin decides it is needed.

## Transition gates

| From                         | To                  | Gate and actor                                                                                                                                                                                                                                       |
| ---------------------------- | ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Backlog                      | Todo                | Austin marks the issue ready with bounded acceptance criteria; assignee remains Austin.                                                                                                                                                              |
| Todo                         | In Progress         | Controller verifies project, Austin assignment, explicit opt-in/selection, no unresolved blockers, available capacity, and an exclusive run claim.                                                                                                   |
| In Progress                  | In Review           | A linked non-draft PR has a current independent pass, evidence and passing required CI.                                                                                                                                                              |
| In Progress                  | Todo                | The controller requeues an unpublished run after a cloud usage limit, when the workspace is untouched, or the worker stopped cleanly and either a local fallback is set or Grok ran it. Austin can also run `factory retry` after execution stopped. |
| In Review                    | In Progress         | Austin requests rework or the required checks/review show concrete changes are needed. Reconcile the existing run/PR before resuming.                                                                                                                |
| Todo, In Progress, In Review | Backlog             | Austin defers or withdraws readiness. Confirm active execution stopped/reconciled first; never silently park a failing issue to hide it.                                                                                                             |
| In Review                    | Done                | An approved merge into the intended base branch is observed and issue/PR identity matches. Workers and the controller do not merge.                                                                                                                  |
| Any nonterminal state        | Canceled, Duplicate | Austin explicitly chooses the terminal outcome; stop/reconcile execution first and retain the reason/duplicate link.                                                                                                                                 |

All other transitions are denied by this policy until explicitly decided. Terminal states are not automatically reopened. A temporary outage does not justify changing the issue to Backlog or Done; pause/reconcile the attempt and report the condition.

```mermaid
stateDiagram-v2
    state "In Progress" as InProgress
    state "In Review" as InReview
    [*] --> Backlog
    Backlog --> Todo: Austin marks ready
    Todo --> InProgress: eligible issue claimed
    InProgress --> InReview: PR and required checks ready
    InReview --> Done: approved merge observed
    InReview --> InProgress: rework requested
    InProgress --> Todo: unpublished run requeued
    InProgress --> Backlog: Austin defers after execution stops
    InReview --> Backlog: Austin defers after execution stops
    Todo --> Backlog: Austin withdraws readiness
    Backlog --> Canceled: Austin cancels
    Todo --> Canceled: Austin cancels
    InProgress --> Canceled: Austin cancels and execution stops
    InReview --> Canceled: Austin cancels and execution stops
    Backlog --> Duplicate: Austin identifies duplicate
    Todo --> Duplicate: Austin identifies duplicate
    InProgress --> Duplicate: Austin identifies duplicate and execution stops
    InReview --> Duplicate: Austin identifies duplicate and execution stops
    Done --> [*]
    Canceled --> [*]
    Duplicate --> [*]
```

The issue lifecycle is deliberately coarser than the internal run lifecycle in [ARCHITECTURE.md](ARCHITECTURE.md). An internal retry or reconnect does not need a Linear state mutation. GitHub/Linear integrations may update state independently; always reconcile the observed state rather than assuming the previous write still holds.

## Keep policy in context; fetch changing facts

1. **Session bootstrap:** load AGENTS.md and the selected issue's compact snapshot. Resolve team status IDs once. Include only issue ID, title, relevant acceptance criteria, assignee, current state, blockers, selected repository/branch, PR link, and run identity as needed.
2. **During coding:** work from that bounded snapshot and the repository instructions. Read large issue threads, project documents, or extra tool schemas only when the task actually requires them. Do not repeatedly enumerate all statuses, teams, projects, or issues.
3. **At a decision point:** refresh the selected issue's state, assignee, blockers, and readiness before dispatch or a state mutation; verify relevant PR/CI facts at review/Done gates. Cached context is not authority for mutable facts.
4. **Mutation:** apply the allowed transition and inspect the returned state/assignee. If state IDs are rejected or names differ, refresh the status mapping and stop guessing. A read-then-write is not atomic, so the controller rechecks state around each write.
5. **Reconnect or failure:** refresh affected facts and reconcile existing effects before retrying. Preserve raw evidence outside the always-loaded context and summarize the outcome into the run record.

This reduces repeated discovery and tool output without a measured token-saving claim. It does not eliminate authenticated calls that perform writes or verify live conditions. The controller owns deterministic eligibility and transition validation, leaving the model to reason about the code change.

## Current enforcement

The local queue verifies eligibility and records In Progress from the host after it claims an issue. The run coordinator verifies the matching PR, commit and CI before recording In Review. The queue returns an issue to Todo only for the requeue cases above. The controller can use one Linear credential for its reads and updates. The worker's Codex or Grok process starts with Linear credentials removed. An operator reconciles interrupted or uncertain transitions using the saved run and Linear state.

A worker's `ready` report hands the candidate to the operator or, with unattended delivery enabled under [ADR 0007](decisions/0007-unattended-delivery.md), to the controller. In both cases follow the [independent review procedure](INDEPENDENT-REVIEW.md). Under [ADR 0010](decisions/0010-automatic-repair.md) the controller may repair findings for up to three review rounds and create one follow-up issue in Backlog, assigned to Austin and without `factory-run`. Keep drafts In Progress until review passes, checks pass and the PR is promoted.

The queue polls only this project and dispatches only issues carrying the `factory-run` opt-in label.

## Reconciling interrupted runs

Automatic pickup never rediscovers In Progress issues. `factory resume`
unpauses polling and prints a report-only sweep of factory-owned dispatch
records, run workspaces, and remote `factory-eval/<uuid>` branches. The
sweep classifies interrupted runs as adopt, re-publish, requeue, parked,
retireable, or needs-operator-decision. Only `factory adopt AS-###`
mutates state: it verifies the issue is still In Progress, Austin-owned,
`factory-run`, and unblocked; re-acquires the exclusive claim before any
mutation; stays In Progress; and starts a new worker in the preserved
workspace with a checkpoint of acceptance criteria, base SHA, git status
and diff, last outcome or failure, and local commits. Runs with an open or
merged PR, or with `commit.json`, `delivery.json`, or `continuation.json`,
take the re-publish or parked path, not adoption. Dirty trees against a
moved main base are parked or requeued fresh-clean, never auto-rebased.
Ambiguous, dirty, or live runs are reported, never touched.
