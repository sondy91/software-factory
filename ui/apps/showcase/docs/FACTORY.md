# Factory component batch — 0.8.0

Historical batch record. Current v0.11 has 40 component prototypes, 4 compositions, 2 planned entries and 46 Storybook entries; see FACTORY-CONTROLS.md and REFERENCE-COVERAGE.md.

## Delivered

The six remaining entries in the initial factory backlog now have working prototypes. The catalog contains **24 component prototypes and 3 compositions**, with no planned-only entries from that initial list. No entry is marked production-ready. Native Storybook has **29 stories/examples**. This is broader prototype coverage, not a claim that the factory backend is implemented.

| Component | Reuse and implementation | Gallery variants |
|---|---|---|
| Subagent activity | Original HEEx parent/child rows and safe session links; Petal progress | default, failed, empty |
| Context/token metrics | Bounded caller-reported counts/cost/budget; Petal progress | default, unknown, overlimit, empty |
| Command palette | Petal command search, keyboard controller, trigger and named native dialog | default, empty, dialog |
| Advanced inputs | Petal searchable model combobox and inputs; server-validated sample settings | default, invalid, readonly |
| Notifications | Bounded inbox state plus real Petal toast group/controller | default, empty, no_results |
| Monitoring charts | Original SVG trends and accessible HTML table; no chart runtime | default, partial, empty, failed |

The composed `/factory` workspace brings these together. An explicit sample-snapshot button changes the displayed state and produces a toast. Settings can be validated, saved and reset locally. Inbox filters, read/dismiss/open actions and navigation are wired to LiveView events. Child-session links lead into the existing explorer. All values are fictional sample data; no model, agent, GitHub, telemetry or infrastructure service is contacted.

Also available at `/gallery/factory_workspace` and `/storybook/examples/factory_workspace`. The offline preview includes their rendered appearance snapshots; server/hook interactions are disabled there.

## Implementation and review roles

At the user's request, **GPT-6.1 Terra** implemented the three component pairs in separate owned source/test/style files. **GPT-6.1 Sol** performed an independent source review after implementation, followed by re-review of the fixes. Integration, builds, HTTP checks and final packaging were coordinated separately.

Sol identified four P2 issues across review and follow-up: rounding could hide a small context overrun; notification text lacked byte/UTF-8 bounds; duplicate/truncated notification IDs could select the wrong row; stricter ID rejection exposed an invalid-toast dereference. Terra fixed these and added regressions. All four were re-reviewed as resolved. See `FACTORY-REVIEW.md` for scope and explicit limits; it is a source review, not browser evidence.

Additional accessibility integration gives the command dialog a server-rendered accessible name, associates native field errors, and maps model validation metadata onto the visible combobox input after mount/update. The adapter preserves upstream lifecycle methods. Real keyboard/focus/announcement behavior still needs browser testing.

## Data and state contracts

`FactoryInsights.attributes/2`, `NavigationComponents.attributes/2` and `Monitoring.fixture/2` provide deterministic examples for the catalog and stories. Production callers own their data and authorization. Component contracts are in INSIGHTS.md, NAVIGATION.md and MONITORING.md.

- Agent rows and labels are bounded; session IDs cannot escape the local route shape. A coordinator without an inspectable session ID is not rendered as a misleading link to one of its children.
- Context capacity is positive or unknown. Overcapacity uses raw counts, independently of rounded display percentages. The progress bar saturates visually; raw numbers and the warning remain visible. Cached tokens are not added again to input counts. Costs are supplied by the caller, not inferred from model names or live rates.
- Navigation accepts only fixed enabled command IDs. Settings reject unavailable fictional models, incompatible reasoning/tool choices, invalid concurrency and unknown approval policies. Read-only settings are enforced in server handlers. Settings persist only within the current LiveView; remount resets them.
- Notifications retain at most 20 candidates. IDs are nonempty valid UTF-8, at most 80 bytes, never truncated, and duplicates retain the first entry. Invalid toast input is ignored. Text is byte- and character-bounded. Row navigation derives from an allowlisted stored destination, never a client URL. Current toast producers reuse fixed IDs, so repeated snapshot toggles update an existing toast instead of creating an unbounded stream.
- Monitoring takes at most 60 valid points, bounded nonnegative values and explicit unknown/partial/error states. SVGs are decorative because every plotted value is in the adjacent table. Each chart uses its own zero-to-maximum scale; slopes across cards should not be compared as though the scales matched. The fictional sample uses a four-worker pool and throughput per 15-minute interval.

No sample setting grants actual execution permission. Existing revision-checked session controls remain separate, with their own one-shot request logic and node-local snapshots.

## Why SVG charts

The pinned Petal chart component wraps ECharts and expects `window.echarts` plus its hook. For these short occupancy/outcome/trend views, original SVG polylines and native HTML avoid another browser dependency and keep the data table usable without a chart engine. Rich zooming, large time-series data, crosshairs and interactive chart analysis are future integration choices. We did not claim Petal's ECharts wrapper was implemented.

## Build boundaries and licenses

No server/npm dependency version changed in this batch. The build includes eight selected Petal hooks: chat composer/scroll, alert dialog, command palette/dialog/trigger, combobox and toast. Unused module exports are tree-shaken; the upstream module's existing small accordion bootstrap helper is retained. No React, chart engine or icon JavaScript package is added.

The CSS subset now includes progress, command, kbd, combobox and toast families. App-owned styles keep neutral light/dark defaults and optional accents. The existing Heroicons 2.2.0 subset was expanded with original search, combobox and notification SVGs. Original files, source references and the existing MIT notice are preserved in `third_party/heroicons/`; no external images or fonts were added. Petal's vendored source remains unchanged. Original component/adapter/chart code is project MIT code.

Exact raw/gzip asset measurements are in `evidence/asset-sizes.json`. The current Petal hook bundle is about 46.7 KB raw / 11.5 KB gzip; the app CSS is about 394 KB raw / 45.5 KB gzip. This is additional CSS/browser code justified by the reused interaction primitives. No browser performance benchmark was run.

## Evidence

- **59 server tests, 0 failures**: fixtures, all catalog variants and native Storybook surfaces, safe routes, read-only/capability validation, bounds/UTF-8/collision regressions, raw overcapacity detection, snapshot changes, toast payloads and settings persistence behavior.
- **124** Phoenix-rendered app/catalog/session page and variation snapshots regenerated for the offline artifact.
- Actual HTTP smoke checks for the factory page, six gallery component families, composed gallery page, native factory example and delivered assets.
- Both compiled stylesheets parse and contain no unresolved Tailwind `@apply` directives. JS syntax checks pass. A Node VM verifies selected hook registration and the visible combobox error adapter; stubs do not prove browser/DOM interactions.
- Supplied Playwright checks now cover command search/no-results/navigation, searchable models, capability errors, saved settings, toasts, inbox actions, and mobile factory layout, in addition to prior control/reconnect checks. The environment's previously observed Chromium Unix-socket restriction prevented browser validation. No screenshots, accessibility audit or visual regression pass is claimed.

Existing MDEx typing and optional QR encoder warnings remain documented; no new project compiler warnings are suppressed.

## Next work

Run the browser suite on a normal local setup and inspect desktop/mobile/light/dark/reduced-motion states. Then connect an authenticated, bounded harness-event adapter and persistent state, keeping rendering contracts independent from the transport. Prioritize real session/subagent relationships, telemetry provenance and event correlation before inventing further decorative components. Package extraction, release/update contracts and a production accessibility audit remain public-release work.
