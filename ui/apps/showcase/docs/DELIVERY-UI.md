# Factory delivery UI

| Route | Workflow |
| --- | --- |
| `/factory/pull-requests?selected=428` | Inspect the sample draft, reported checks, and changed files. Follow the links to task 145 and run 1866. |
| `/factory/tasks/new` | Queue a manual task or a task with a supplied Linear issue key. Enter a title, description, priority, and acceptance criteria for the sample repository. |
| `/factory/inbox` | Filter blocked runs, clarifications, and approvals. Open the corresponding run, task, or session. |
| `/factory/agents/manage` | Add a preview worker. Choose a role, model, and capacity. |
| `/factory/agents/manage?worker=worker-5` | Inspect a worker with no recent check-in and edit its configuration. |

Pull request records supplied by a host can provide a GitHub link for the matching fully qualified repository and PR number. Fixtures have no external provider URL. The inbox links to individual sessions for context and actions. Both forms validate server-side. Task and worker changes are shared across preview tabs until app restart. The Linear option records a supplied key and prevents duplicate queue entries for that key. The browser download is a static preview with navigation and PR file selection. Form submission requires the Phoenix server.

## Connecting the operator console

The consuming factory already owns the single-repository Linear opt-in, exclusive claim, worker attempt, review, and draft publisher. Its separately maintained local console is the integration point. This prototype uses sample records and its queue is for UI evaluation.

A useful first import is one operator-selected controller run, with the following projection:

| Display | Source |
| --- | --- |
| Issue and repository | Controller manifest issue key, issue URL, and fully qualified repository |
| Base and head | Controller manifest base ref and base SHA, plus the operator-reviewed worker commit from the handoff |
| Linked draft PR | Controller's verified PR result with the matching repository, issue, and head commit |
| Check state | Required checks observed on the exact head commit, along with observation time and missing or stale evidence states |
| Attention | Controller's observed blocker or operator review requirement, with its run identity |

Keep the first integration read-only on the factory's loopback console. Use explicitly selected run data, bounded typed fields, sanitized summaries, and source provenance. Store credentials and raw workspaces with the controller. Publishing and tracker transitions continue through the existing operator gates. The prototype does not connect to that runtime.

## Verification

The gallery and Storybook contain the new forms, browsers, and compositions. Server tests cover duplicate issue intake, validation, worker saves, inbox filters, matching GitHub URLs, and bidirectional PR/task/run links. Browser layout and focus behavior still need direct verification.

Version 0.18 passes 214 server tests and 22 HTTP checks. The offline catalog contains 395 rendered routes and variations. A second source review found that worker saves needed to refresh already-open directory tabs; directory subscriptions now refresh on saves.
