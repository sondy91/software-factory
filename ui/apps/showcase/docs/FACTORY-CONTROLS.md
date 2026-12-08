# Factory controls — v0.11.0

Four planned entries now have implementations: clarification questionnaire, operational data table, responsive sidebar and bounded streaming response. Inventory: **40 component prototypes, 4 compositions and 2 planned entries**, across **46 registry entries**. Native Storybook has **46 stories/examples**. No entry is production-ready.

| Component | Implementation | Where to try it |
| --- | --- | --- |
| Structured clarifications | Server-owned single/multiple-choice and text questions; validation, revision checks, completed receipt and reset | Workbench, gallery, Storybook |
| Data table | Public Petal DataTable/State/List engine, sorting, search, page size and pagination | Factory, gallery, Storybook |
| Sidebar | Fixed local destinations, current-page state, native disclosures and mobile layout | Factory page layout, gallery, Storybook |
| Streaming response | Bounded plain text, ordered fragments and cursor; shared finite node-local simulator | Workbench, gallery, Storybook |

## Behavior and boundaries

The operational table has 12 sample rows and starts at five per page. The first four link to known baseline sessions; the remaining eight are separate sample work items without fabricated session destinations. Sort/search/page controls use Petal's event mode, fixed fields and bounded values. There is no database adapter, row selection or filter editor. The app labels the table as a region; the pinned Petal component does not expose a caption/aria-label slot for its inner table. The standalone factory layout adds the sidebar; gallery and native factory examples render the composition body without the surrounding page navigation.

The questionnaire asks what the agent should do next, which priorities matter, and what constraints apply. Answers remain local. It validates the current questionnaire ID/revision, rejects unknown question/option IDs and malformed selections, and enforces server-owned readonly/disconnected state. Save locks the completed form; reset advances the revision and clears it. Neither action sends an instruction to a real agent.

The reusable response state accepts the next fragment for the current run ID and epoch, ignores duplicates, rejects gaps/stale events and caps fragments at 2,048 bytes, total text at 16,384 bytes, and retained chunks at 64. It displays escaped plain text, not Markdown. Cancellation/failure/completion retain partial text. The demo exposes start/pause/resume/reset with four fixed fragments, normally spaced 650 ms apart. Timer tokens prevent queued ticks from a prior pause/reset advancing the current run.

The app supervises one shared demo response after PubSub. Connected workbench mounts read its node-local snapshot; repeated subscriptions are idempotent. Notifications invalidate state, and handlers fetch the latest snapshot, so queued older notices cannot roll the UI backwards. Native Storybook forwards the same callback. Static gallery variants stay separate until a user invokes simulator controls; inactive gallery entries cannot act on the shared demo. The snapshot recovers during a reconnect/remount within the node's lifetime. A process/node restart clears it. This is no durable event log, authenticated provider stream or production reconnect guarantee.

These boundaries are explicit: there are no provider, repository, upload or harness calls. Original session controls and historical outputs remain separate simulations. See OPERATIONS.md, CLARIFICATIONS.md and RESPONSE.md for APIs.

## Reuse, styles and licensing

The data table reuses existing public MIT Petal 4.18 source rather than implementing another query widget. Event mode needs no new browser hook. CSS selection now includes data-table, table, pagination and skeleton families. Two original MIT Heroicons pagination chevrons were added with their source references and existing notice. No Hex/npm dependency changed; React, paid components and premium AI Canvas source remain absent.

Questionnaire/sidebar/response rendering is original MIT HEEx and CSS informed by public patterns and native HTML. Tokens follow the same neutral black/white light/dark themes. The table select retains its arrow spacing; labels/buttons use the existing scale, and reduced-motion rules are present. No browser rendering result is implied.

## Review and evidence

Terra implemented the components; Sol independently reviewed them and host integration. Sol found a dataset-shrink paging defect and a search-empty-message defect. Both were fixed with regressions and re-reviewed. See FACTORY-CONTROLS-REVIEW.md; no unresolved concrete finding remains in the reviewed scope.

- **126 server tests, 0 failures**: all gallery variations/native stories, table queries/pages/shrinkage, bounded inputs/escaping, questionnaire stale/replay/policy checks, stream sequence/gap/byte limits, timer invalidation, PubSub invalidations, latest-snapshot refresh, remount recovery, subscription idempotence, static-variant isolation and inactive-entry guards.
- **25 HTTP checks** pass for routes, variations, composed examples, native stories and CSS (`evidence/factory-control-http-smoke.txt`).
- App/Storybook CSS parsing and required family/icon checks pass, with no unresolved Tailwind directives. Supplied browser script syntax passes; its new scenarios are unexecuted here.
- App CSS: **468,055 raw / 53,638 gzip bytes**. Petal JS remains **46,741 raw / 11,511 gzip bytes**. No browser performance benchmark was run.

Browser access was denied by policy in the preceding batch; no alternate route was attempted here. There are no new screenshots, keyboard/focus/assistive-technology tests, live WebSocket browser reconnect tests, layout or visual-regression results. Server callback/PubSub checks do not establish those behaviors. Existing upstream MDEx and optional QR encoder warnings remain; application warnings were not suppressed.

## Next

The two planned catalog entries are menus/popovers and resizable workspaces. Reuse and verify their browser controllers as a focused batch. Real authentication, durable run/event identity, provider streaming, data adapters and accessibility/visual validation remain release work even after prototype coverage expands.

The offline artifact was regenerated from **204 actual Phoenix-rendered routes/variations**. Its server action controls are disabled; local appearance helpers do not demonstrate LiveView behavior.
