# Menus, popovers and resizable workspace — v0.12.0

The last two planned entries in the current catalog now have implementations: **42 component prototypes, 4 compositions, 0 planned entries**, across **46 registry entries**. Native PhoenixStorybook has **48 stories/examples** (including supplementary examples). These counts describe prototype coverage, not production readiness or complete parity with shadcn/AI Elements.

| Component | Foundation and behavior | Examples |
| --- | --- | --- |
| Menus and popovers | Public MIT Petal context menu; app-owned named native popover using Petal positioning; fixed session links, local pin and preference receipts | `/gallery/overlay_primitives`, `/storybook/interaction/overlay_primitives`, `/workbench` |
| Resizable workspace | Public MIT Petal pointer/keyboard controller, two constrained code/output panes, app adapter for reset and context changes | `/gallery/resizable_workspace`, `/storybook/developer_tools/resizable_workspace`, `/workbench` |

## Architecture and contracts

The server owns demo action state and current context identity. The browser owns transient open state, pointer interactions and live split geometry. Petal's updated callback restores geometry and separator ARIA after ordinary LiveView patches. A new host context ends an active drag without committing stale work and resets defaults. Reset messages and resize events carry both group ID and context token; the host validates against its own current context. Tokens prevent cross-specimen stale events; they are not authorization credentials.

The overlay validates fixed session identity, current revision, host context token and read-only/disconnected/empty flags. Only active overlay/workbench specimens accept overlay events. This closes a delayed-event issue found by independent review. Fixed links open existing demo routes; cancel is disabled. No harness command is executed.

`OVERLAYS.md` and `WORKSPACE.md` document attributes, slots, events, IDs, compatibility requirements and ownership. Hook registration adds PetalContextMenu, PetalPopover and an app-owned WorkspaceResizable adapter registered as PetalResizable, bringing the selected Petal hook registry to eleven. The selected CSS now also includes context-menu, dropdown anatomy, popover and resizable families. No runtime dependency or React code was added.

The click-open panel is a named native auto popover with ordinary Tab navigation, not a simulated dropdown menu with incomplete keyboard behavior. The context menu delegates roving keyboard interactions to Petal. Native popover support is required for the click panel; older browsers need a separately tested fallback. The resize separator keeps its explicit horizontal/vertical axis on mobile; each pane scrolls rather than changing only the CSS axis.

## Evidence and review

Terra implemented the component families and adapter; Sol independently reviewed them and re-reviewed the fixes. See `INTERACTIONS-REVIEW.md`.

- **140 server tests, 0 failures**, including every registry variation/native story, named overlay markup, component ID uniqueness, stale revision/context rejection, read-only controls, bounded percentages, inactive-context rejection and trusted reset routing.
- **15 new actual HTTP checks** passed (`evidence/interactions-http-smoke.txt`). The existing 25 factory-control and 23 AI-pattern HTTP checks also passed after updating the now-empty planned filter expectation.
- **Node adapter checks pass** for upstream keyboard/constraint calculations, patch reassertion, targeted/token-checked reset, enriched commits, pointer cleanup, context changes and listener removal. Stubs verify adapter logic; they are not browser tests.
- App and Storybook CSS parse, required families are included, and supplied browser/offline scripts pass syntax checks. The offline artifact contains **210 actual Phoenix-rendered routes/variations** with backend/resize controls disabled.
- App CSS: **503,292 raw / 56,956 gzip bytes**. Selected Petal JS: **64,434 raw / 16,048 gzip bytes**. Asset size grew for three reused interaction controllers; no latency or browser performance benchmark was run.

Browser access remains unavailable after the previous policy denial. No alternate browser surface was attempted. Focus restoration, keyboard/touch behavior, light dismiss, real DOM patch ordering, mobile overflow, visual contrast, reduced motion and WebSocket reconnect behavior remain unverified. There are no new screenshots or visual-regression results. Existing upstream MDEx and optional EQRCode warnings remain.

## Highest priorities after this batch

| Priority | Work | Why it matters / completion target |
| --- | --- | --- |
| P0 | Browser, accessibility and visual verification | Run the supplied suite in a permitted browser; inspect dark/light/mobile, overlays, pointer/keyboard resize, reduced motion and reconnect; review screenshots and keyboard/assistive-technology results. |
| P1 | Real session event adapter and replay | One session/run/attempt/event contract for stdout, stderr, tool calls/results, public activity and chat; ordered cursor recovery, bounded buffers and redaction. Existing viewers should share real identity and timestamps. |
| P1 | Durable authenticated approvals and steering | Actor/action binding, expected revision, expiry, replay rejection and audit receipts that survive restart; connect existing controls to a real harness only after those contracts exist. |
| P2 | Rich chat message actions and safe response rendering | Copy/retry/fork controls with explicit attempt boundaries, Markdown/code support and citation linkage; audit renderer and browser behavior before loading dependencies. |
| P2 | Deep session workspace | Compose the existing log/trace/chat/code panels using the new split primitive; add per-session layout persistence and focused event navigation before considering virtualization or PTY. |

Use free Petal controls for remaining general UI primitives when the actual flow needs them. A full terminal emulator, graph editor, drag-reorder queue, avatar/carousel/calendar and decorative AI Canvas cards are lower priority than a working observed agent session. Premium source remains excluded.
