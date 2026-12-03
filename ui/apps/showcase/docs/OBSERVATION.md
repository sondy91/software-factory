# Session observation workspace — v0.13.0

A deeper session view now combines the existing library components at `/sessions/:id/observe`. Open it from Factory's **Observe active session** link or any historical session page. It is also a gallery composition and native Storybook example. Inventory: **43 component prototypes, 5 compositions, 48 registry entries and 50 native stories/examples**. No entry is production-ready.

## What changed

- A read-only session conversation component renders operator/agent turns with shared event selection.
- Conversation, execution timeline, trace, inspector and stdout/stderr project from one validated session/run/attempt snapshot.
- Selecting a message or tool event opens its payload. Output query, channel and selected-event filters intersect. Clearing selection retains text/channel filters.
- Resizable panes place conversation beside payload/output. Their labels are now configurable; the existing browser-owned geometry and reset/context lifecycle remain intact.
- Reset, Play, Pause and Step reveal an ordered event prefix using local LiveView timers. Future or forged event IDs cannot reveal hidden events. Reset/pause/navigation invalidate pending ticks and old action contexts.
- A read-only adapter behaviour separates snapshot acquisition from normalization/projection. The current adapter uses existing fixtures for four known sample sessions. No external worker, provider or tool is called.

The initial view shows the complete fixture for inspection. Reset then Play to reveal events every 650 ms; Step advances one event. Completion stops playback. This replay is local to the viewer and does not change agent execution or existing session controls. Reload/remount shows the complete fixture in paused state; there is no durable viewer cursor. Timeline ordering uses source sequence; source timestamps are retained as display metadata.

## Event and ownership contracts

`SessionFeed.snapshot/2` validates one coherent snapshot with at most 200 events, unique IDs, consecutive sequence numbers and matching session/run/attempt identity. Output must reference an earlier non-output event. `read_after/3` returns at most 50 records after a valid cursor; the current replay presents prefixes of a snapshot rather than subscribing to a live transport. Non-output display fields are required, IDs use a shared ASCII contract, message time is bounded to 128 bytes, and retained strings/known input fields are copied. Unknown fields and unrecognized nested input keys are dropped. This is an allowlisted display schema, not a general arbitrary payload renderer.

The metadata lookup is currently tied to the four known fixture sessions. Supporting real sessions requires a real authorized session catalog as well as a harness adapter; merely implementing the behaviour does not remove that restriction. `SESSION-FEED.md` and `OBSERVATION-COMPONENTS.md` document the current API.

Per-view context tokens prevent delayed UI actions or layout events from affecting a replacement session/specimen. They are not authorization credentials. Server code owns identity, visible prefix, selection and receipts. Petal owns pointer/keyboard geometry; LiveView patches ordinary content. The observation route adds no execution/cancel/approval action. Historical control fixtures remain explicitly separate. Partial replay has no export link that could be mistaken for an export of the visible prefix.

## Review, verification and limits

GPT-6.1 Terra implemented the feed/components; GPT-6.1 Sol independently reviewed source and integration. Review found a mistaken stylesheet import, divergent message validation/bounds, and unsafe optional tool-output access. The fixes align feed/view contracts, preserve all 200 valid messages, remove absent payload fields and use safe optional lookups. Regressions cover the cases. See `OBSERVATION-REVIEW.md`.

- **155 server tests, 0 failures**: every catalog variation and native story, four observed sessions/unknown ID, envelope validation, cross-attempt and correlation rejection, 200-message coverage, escaping/bounds, visible-event selection, filter intersections, cursor exhaustion, stale timer/action rejection, layout targeting and optional output.
- **15 new HTTP checks pass** for observed session routes, factory/session links, gallery variants, native examples and CSS. The previous 15 interaction HTTP checks also pass.
- The existing Node resize adapter checks pass. Supplied browser assertions and offline preview script pass syntax checks; browser assertions were not run.
- Compiled app/Storybook CSS parses and contains the required observation and resize rules with no unresolved import/build directives.
- App CSS: **505,970 raw / 57,350 gzip bytes**. Petal JS remains **64,434 raw / 16,048 gzip bytes**; no new JS hook/runtime dependency was added.
- Offline preview: **220 actual Phoenix-rendered routes/variations**, including all four observed sessions. Server/replay/resize action controls remain disabled there.

Browser access remains unavailable after the prior policy denial. No alternate surface was attempted. There are no new screenshots, keyboard/focus/a11y, visual-regression, mobile-layout or real WebSocket reconnect results. Source and server checks do not establish these behaviors. Existing upstream MDEx and optional EQRCode warnings remain.

## Next work

1. Connect one real read-only harness session through an authorized session catalog and adapter: preserve event IDs, run/attempt boundaries and source timestamps; add cursor/gap recovery, backpressure and redaction.
2. Run browser/accessibility/visual verification in a permitted environment before treating this UI as reliable for live operations.
3. Add durable authenticated approvals/steering and action audit receipts. Keep real actions separate from read-only event ingestion until identity and replay protections are implemented.
4. Add explicit message copy/retry/fork and persisted workspace layout only where their real backend contracts exist. Benchmark long logs before adding virtualization or a full terminal emulator.
