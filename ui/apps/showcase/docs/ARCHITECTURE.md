# ADR 001 — Phoenix rendering with portable style and browser primitives

Status: proposed; demonstrated by an isolated prototype. Date: 2026-11-14.

## Decision

Publish a Phoenix AI operations extension. Keep data and authorization server-owned; use function components for rendering. Share a namespaced semantic CSS/token contract across HEEx and ordinary HTML. Use the free MIT Petal Components package for shared controls. Version 0.6 integrates a focused subset; further adoption follows the same contract. See PETAL.md. Use browser hooks for APIs LiveView.JS cannot directly express, such as `dialog.showModal()`, scroll measurements and complex editors.

No React, Lit, animation or icon JavaScript runtime, downloaded font or external image is required. Tailwind is now a build-time dependency for Petal styles; prebuilt assets are included. Browser baseline is Phoenix + LiveView clients and small hooks. Two static Lucide SVGs are included with upstream notices; `LiveforgeUI.Icons.icon/1` provides a server-rendered icon boundary. The production architecture permits optional rich modules when justified.

## Package shape

Proposed repository:

- `packages/liveforge/`: Hex package; components grouped by task/plan/tool/approval/thread/activity, Elixir attributes and slots.
- `packages/styles/`: portable tokens, reset scope and component CSS; npm export and copied static assets.
- `packages/browser/`: lifecycle-safe controllers/hooks, optional adapters for selected primitives.
- `registry/`: versioned JSON component manifests, source hashes, dependencies, license, example usage and state contracts.
- `showcase/`: Phoenix gallery, deterministic fixtures and complete screens.
- `docs/`: API contracts, decision records, integration and accessibility evidence.

The prototype keeps these in one small application (`lib/liveforge_web/components.ex`, `assets/app.js`, `priv/static/assets/app.css`) until interfaces stabilize. The working name is not a trademark claim.

## State and DOM ownership

| Concern | Owner | Boundary |
|---|---|---|
| Run status, plans, approval decision, output history | Server | PubSub messages update LiveView assigns/streams |
| Dialog open state/focus | Native browser + Approval hook | Ignore only fixed dialog subtree in demo; dynamic approval content must use a reviewed update contract |
| Theme/accent | Browser preference | Saved locally; Workspace hook preserves across server patches |
| Logs | Server owns rows, browser owns scroll | Stream child IDs stable; hook never modifies row text |
| Tool disclosure | Native details | Browser open state; test patches before supporting server-controlled expansion |
| Rich editor/chart (future) | Isolated browser island | Dedicated ignored container; JSON events/properties; explicit teardown |

LiveView JS dispatch opens the dialog locally without a server round trip. Approve/deny is a server event and the UI closes on its acknowledgement. The demo intentionally grants no real permission. Production requires request IDs, immutable action parameters, expiry, actor authorization and compare-and-set decision persistence. Reconnect must not replay an executed action. A shared GenServer preserves the sample run across socket reconnects, but not process/node restarts; a durable event store is a later milestone.

Streams must have bounded history and stable row identities. Initial mount and reconnect receive a snapshot; subsequent events append deltas rather than re-rendering the whole log. Production should batch high-rate output (e.g. 50–100ms), cap per-client buffered bytes, backfill by cursor, and use retention beyond the LiveView process. A log is not an interactive terminal.

## Tokens and design rules

Use three layers: primitive scales → semantic roles → component overrides. Roles: background, surface, raised, text, muted text, border, accent, accent-on, warning, danger; add success independent of accent before release. Use CSS variables, named size/variant/state enums, 4/8px spacing rhythm, 7/12px radii, restrained elevations, system UI font and monospace for code. Light and dark values are explicit; accent theme is orthogonal. Neutral is the default: black primary buttons in light mode and white primary buttons in dark mode. Mint/violet remain opt-in across light/dark. Avoid mixing multiple vendor resets and utility systems globally.

Motion: immediate button feedback; 140ms local affordances; longer motion only for meaningful progress. Activity orbit is decorative and CSS-only. `prefers-reduced-motion` disables animations/transitions. No information is conveyed solely by motion/color; text status remains visible. Layout collapses to one column at 760px, with persistent navigation links rather than a new menu widget.

## APIs

```heex
<.agent_card id="run-142" issue="SF-142" title="Fix token refresh"
  worker="Wraith-01" status="running" progress={42}>
  <:actions><button phx-click="inspect">Inspect run</button></:actions>
</.agent_card>
<.tool_panel id="tool-14" name="Verification" command="mix test" status="complete">
  <p>12 tests passed</p>
</.tool_panel>
```

All text is escaped by HEEx. Slots allow semantic composition; avoid raw HTML injection. Future public APIs need global attribute forwarding, class merging rules, explicit size variants, localization hooks and stable data attributes. Prototype approval and chat event names are demo-specific, and must become callback/JS attributes before package extraction. IDs must be unique within a LiveView. Status enum validation belongs in render contracts plus tests; runtime data still needs validation.

## Agent-readable installation

A registry entry should specify component name/version, compatible Phoenix/LiveView versions, source hash, SPDX license, source files, required hooks, CSS token roles, event schemas, slot contracts, keyboard behavior, data ownership, reconnect expectations and examples. Start with deterministic Mix tasks (`mix liveforge.add task plan`) and a local JSON manifest. Add MCP only when it improves discovery/install over that contract. Never give a registry installer unrestricted shell execution, overwrite customized files silently or conceal commercial dependencies. Maintain generated-file hashes and emit a diff on upgrade.

## Distribution and performance

Ship a versioned Hex rendering package with a documented browser asset entry and semantic CSS. Offer source installation only for components intended to be customized; updates need three-way diffs. Keep optional terminal/editor/chart modules separate. Generic HTML consumers can use the same style and DOM contracts with Go/FastAPI templates; they cannot reuse HEEx rendering or LiveView state directly.

Measure compressed route bytes, style/layout time, patches per second, per-socket memory and input-to-feedback latency. A smaller JS bundle is not sufficient justification if accessibility or integration maintenance worsens. No comparative performance benchmark has yet been run; relative architectural claims in the report are hypotheses.

## Alternatives

A full Phoenix-only rewrite duplicates composite behavior; a wholesale Basecoat adapter inherits imperative lifecycle work; a universal Web Component layer adds SSR/form/property bridges before cross-framework demand is established. Rich Web Components remain viable isolated modules. Building atop paid Fluxon may be excellent for an application, but cannot establish redistribution rights for an open-source foundation.


## Session control state boundary (0.7)

A pure revision-checked transition module separates domain behavior from Petal rendering. An optional supervised node-local demo store serializes decisions and distributes snapshots through PubSub. Catalog/Storybook examples retain isolated caller-owned state. Instructions and receipts are bounded; permission IDs are renewed per attempt. See SESSION-CONTROLS.md for event contracts, remount behavior, browser ownership and production gaps.


## Factory workspace integration 0.8

Separate bounded presentation adapters feed insights, navigation/settings and monitoring/inbox components. The caller owns state; FactoryLive composes the six families with local simulation events. Native Storybook and gallery use the same components. The new browser boundary adds selected Petal command/combobox/toast hooks and an app-owned combobox validation adapter; small monitoring charts remain server-rendered SVG plus a table. See FACTORY.md for event/data boundaries and runtime costs.


## Delivery workflow update 0.9

The local `Liveforge.Workflow` coordinator scopes history by session and artifacts by session plus attempt, using bounded component adapters. Explicit check snapshots are not inferred from completion state. No new JavaScript or dependency is required. See WORKFLOW.md for the composition and transition contracts. A real adapter must unify these isolated demo identities with the existing session explorer.


## AI pattern update 0.10

A new local Workbench coordinator composes diagnostics, evidence, turn state and prompt state at /workbench. Function components remain transport-independent. Checkpoint restore changes only demo turns; prompt actions create bounded local receipts. No new runtime dependency or hook was introduced. See AI-PATTERNS.md.


## Factory controls update 0.11

The new response demo is a supervised bounded GenServer with opaque timer invalidation tokens and PubSub notices. Hosts subscribe idempotently and fetch the latest snapshot on notices/remount. Other variants retain static fixtures. This is node-local recovery, not durable transport. Petal data table event mode adds server query controls without a new hook. See FACTORY-CONTROLS.md.


## Interaction ownership update 0.12

Reuse public MIT Petal ContextMenu, Popover positioning and Resizable controllers. Named native popover markup remains app-owned. The resize adapter enriches commits with group/context identity, validates targeted resets and cancels abandoned pointer sessions on context changes. Server handlers own action/revision/context checks and receipts; hooks own transient geometry and top-layer positioning. Normal patches preserve sizes; remount/context change resets defaults. Context tokens prevent stale demo events and are not authorization. No new runtime dependency; eleven selected Petal hooks. See OVERLAYS.md, WORKSPACE.md and INTERACTIONS.md.


## Session observation update 0.13

The read-only SessionFeedAdapter supplies a snapshot; SessionFeed validates fixed identity/sequence/correlation and projects timeline, logs and messages. ObservationLive owns a local bounded prefix and selection; generation tokens reject delayed replay/layout actions after navigation. Each viewer replay is independent. Browser split geometry remains in Petal. Real session discovery, transport, persistence, authorization and recovery are still absent. See SESSION-FEED.md and OBSERVATION.md.


## Message actions update 0.14

Conversation exposes an optional per-message actions slot. The small MessageClipboard application hook owns browser clipboard feedback/lifecycle; the host owns canonical message selection, view context and source/action revision. FollowupDraft preserves dirty text until explicit replacement and invalidates old consent/form events. Draft receipts retain source scope and bounded preview options; no harness action is invoked. Existing Prompt components accept optional context/revision fields. See FOLLOWUP.md.


## Rich response update 0.15

The existing MDEx Native Comrak parser supplies an AST; a bounded original converter emits a fixed node vocabulary rendered through escaped HEEx. No raw HTML or browser Markdown runtime is used. Source text remains in the bounded response accumulator; presentation has no provider authority. Code primitive fallback preserves partial tokens, and existing clipboard hooks invalidate asynchronous feedback across patches. Native parser budgets are cooperative and exclude conversion/highlighting time.


## Darkhold entry update 0.16

A shared Theme registry and native select replace duplicated picker option lists. The local hook normalizes/persists accent choices and synchronizes hosts; Workspace preserves the chosen palette through patches. Primary solid, readable accent and decorative brand tokens are distinct. Storybook default light tokens remain in an earlier layer. BrandComponents thinly wrap existing Petal inputs/buttons/spinner; LoginComponents compose those with original SVG/CSS. Login preview events contain action/context metadata only; real auth belongs to the consuming application.

## Interactive foundations (v0.20)

ChoiceComponents, InteractiveComponents and DisclosureComponents wrap the existing public MIT Petal behavior and native browser controls. Each has an individual gallery/Storybook entry and token styles. Local hooks reconcile tabs, menu expanded state and combobox validation after LiveView patches. Native details provides disclosure without a hook. Content remains patchable; no ignored subtree or React runtime is introduced. See FOUNDATIONS.md for the API and limits.

## Structure foundations (v0.22)

StructureComponents supplies native alerts, breadcrumbs, grouped form controls, scroll regions, semantic tables and an edge-positioned dialog wrapper. Native radios/checkboxes own segmented choice behavior. Tables compose the scroll region and keep domain selection/sorting outside the primitive. Sheets delegate to the existing dialog hook and preserve patchable content; CSS controls edge placement and reduced-motion transitions. See FOUNDATIONS.md for contracts and browser acceptance limits.

## Composed controls (v0.23)

ControlPrimitives composes the shared input/button APIs and existing Petal confirmation behavior. FieldAttributes centralizes reusable field help/error semantics. The single-thumb integer range stays native; its hook updates local visual feedback only and leaves values/form events to LiveView. Existing domain session controls remain in ControlComponents. Browser acceptance remains a release gate; a prepared v0.23 browser script is documented in FOUNDATIONS.md.

## Choice capability boundaries (v0.24)

Multiple and remote choice extend ChoiceComponents.combobox_field without adding primitive inventory entries. Petal owns selection/chips/debounce; the extracted local adapter handles field validation composition and remote request lifetime/error feedback. Native select values remain caller-owned and must retain selected records across patches. Remote list/chip islands have one browser writer, and a dedicated ignored status node holds transient request feedback. Query/result budgets and event targets are explicit. The demo searches local records; production caller integrations and browser acceptance remain separate work.
