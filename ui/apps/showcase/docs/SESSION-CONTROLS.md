# Session controls — 0.7.0

## What is implemented

A reusable Phoenix function component composed from free MIT Petal buttons, textarea input and native alert dialog. It is available in:

- `/gallery/intervention_controls`: isolated component, eight fixture variations.
- `/gallery/session_workspace`: composed with identity and event inspection.
- `/sessions/:id`: shared node-local session simulation.
- `/storybook/interaction/session_controls`: native component stories.
- `/storybook/examples/session_interventions`: isolated interactive state playground.
- `/storybook/examples/session_workspace`: composed interactive session example.

Variants: running, awaiting permission, failed, cancelled, complete, disconnected, read-only and empty. The neutral theme and reduced-motion styles continue to apply. No new package, icon, font, paid source or browser runtime was added.

The current catalog contains **18 component prototypes, 2 compositions and 6 planned entries**. Native Storybook has **22 stories/examples**. All remain prototypes.

## Behavior

| Action | Allowed state | Simulated result |
|---|---|---|
| Cancel | Running or awaiting | Cancelled; pending permission is cancelled |
| Retry | Failed or cancelled | New attempt; running, or awaiting a fresh permission if the original run required it |
| Queue instruction | Running or awaiting | Bounded operator-context receipt for this attempt |
| Allow once | Awaiting, matching pending request | Request approved once; session running |
| Deny request | Awaiting, matching pending request | Request denied; session failed |

Complete, disconnected and read-only states reject unavailable actions on the server as well as disabling their controls. Cancel opens a confirmation dialog. Permission details remain visible, including the operation, repository, branch, base, draft flag, attempt-specific request ID and decision state.

No agent, shell command or GitHub operation runs. A retry changes the simulated attempt counter; it does not generate tool output. Existing timelines, source artifacts, traces and stdout/stderr are explicitly labeled historical attempt-1 fixtures. New operator receipts are displayed separately above them.

## Component contract

```heex
<.session_controls
  id="session-controls"
  state={@control_state}
  feedback={@control_feedback}
  on_action="session_control"
/>
```

`state` is a caller-owned map from `Liveforge.SessionControlState.new/1` or an adapter with the same contract: session ID, status, attempt, revision, connected/writable flags, optional scoped permission, bounded instructions/history and current notice. `nil` renders the empty state. The component renders escaped values and never invokes the store itself.

The event payload contains `action`, `session_id`, `revision`, optional `request_id`, and, for steering, `instruction` and `form_id`. Actions are fixed strings; no user-controlled atoms, commands, file paths or callback names are executed. Production adapters must supply authenticated actor policy and their own capabilities rather than trusting a writable flag from a client.

## State, receipts and concurrency

`SessionControlState.transition/2` is pure. It requires the expected revision and session ID, checks transport/access/state, and binds permission responses to the pending request ID. Accepted transitions increment the revision and append one receipt. Repeated/stale requests return an error and never replay the action.

Instructions accept 1–500 trimmed grapheme characters and at most 4,000 UTF-8 bytes. The most recent 20 instructions and 20 receipts are retained. Denied/cancelled permission requests cannot be reused; retry creates a new attempt-specific request ID and requires a new decision.

`SessionControlStore` serializes transitions for the four known fixture sessions in a supervised GenServer and publishes accepted changes through Phoenix PubSub. Unknown session IDs do not allocate state. The session explorer reads snapshots on mount and after updates, overlays live statuses in its session list, and re-fetches current snapshots so queued older PubSub payloads cannot roll state back. Filters include cancelled sessions.

These node-local snapshots survive LiveView remounts, but **not store/node restarts**. Catalog and Storybook examples use isolated pure state, so exploring them does not alter shared explorer sessions. `SessionControlStore.reset/0` resets the shared demo for local testing; it is not exposed as a web action.

## Browser ownership and acknowledgement

Petal owns the native dialog lifecycle and focus behavior. Our adapter closes a control dialog when an accepted state update invalidates its session snapshot, including updates from peers. These UI closures are presentation behavior; the server transition decides whether an action was accepted.

`InstructionForm` uses the native form reset API only after the server accepts an instruction and sends an acknowledgement for that exact form ID. Rejected drafts remain available to edit. Permission state is updated from the server; a closed dialog alone is never treated as a successful action.

## Verification

- **38 server tests pass**, including concurrent allow/deny requests, stale revisions, request binding, one-shot decisions, retry attempt renewal, bounded instructions/history, read-only/disconnected/completed states, cross-session rejection, escaped receipts, isolated examples, targeted acknowledgements and remount snapshot recovery.
- All **101** catalog/console/session snapshots and **22** native Storybook stories/examples render across the server and HTTP checks.
- Actual HTTP smoke checks exercise all control surfaces and verify that a new session request renders an accepted permission snapshot while a replay is rejected.
- Both stylesheets parse with no remaining Tailwind `@apply` directives. JavaScript syntax checks pass. Form acknowledgement and dialog invalidation ID matching were exercised in a Node VM with stubs; this is not a DOM/browser test.
- The supplied Playwright suite now covers cancel-dialog focus/Escape, allow once, retry, instruction clearing, unavailable states, peer updates and reconnect. Its execution remains blocked by the environment's previously observed Chromium Unix-socket restriction. Browser layout, focus, patch behavior, reduced motion and screenshots remain unverified.

## Remaining work

Next component: subagent activity, composed from reusable session links, badges and progress indicators. Before real harness integration, add actor authorization, durable/idempotent command receipts, transport-backed capabilities, permission expiry and an execution acknowledgement protocol. Validate the current browser interactions and mobile/theme appearance on a normal local setup before treating the controls as production-ready.

All new domain/rendering/hook adapter code is original project MIT code. Petal's source is reused under its retained MIT notice; no proprietary source or new third-party dependency is included.
