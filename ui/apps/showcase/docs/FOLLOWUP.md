# Message actions and source-bound follow-ups — v0.14.0

The session observation workspace now includes Copy message, Inspect, and Prepare follow-up for each visible conversation turn. The same component has five gallery and native Storybook variations. Inventory: **44 component prototypes, 5 compositions, 49 registry entries, and 51 native stories/examples**. No entry is production-ready.

## Behavior

Copy uses the browser Clipboard API. A native Select text manually disclosure exposes the normalized message text if clipboard access is unavailable; no legacy clipboard command is used. Generation checks suppress stale feedback after another request, LiveView update or destruction, and clean up timers/listeners. They cannot cancel a clipboard write already handed to the browser. Actual permission behavior still requires browser verification.

Inspect selects the message in the shared event inspector. Prepare follow-up resolves a currently visible message from the server-owned snapshot; client-supplied text, session or attempt fields do not select the content. The draft records source session, run, attempt and message identity. Its excerpt is capped to a valid UTF-8 prefix of 3000 bytes and then 900 graphemes, leaving room for the source heading within the existing prompt limits.

An existing non-empty draft is preserved until the user chooses Replace draft or Keep current draft. Every replacement proposal and keep/replace decision advances the revision, so old confirmation events cannot authorize a later proposal of the same message. Form events carry the current host context and source/action revision; stale forms cannot overwrite a replacement draft or recreate a submitted preview. Connected/read-only policy is checked by the state owner.

The existing prompt component supplies known fictional models and sample reference options. Saving creates at most five local receipts containing prompt text, selected preview options and source scope. The interface explicitly states that no instruction is sent. There is no retry, fork, provider call or harness execution. Resetting the local event replay preserves an already prepared draft; hidden/future messages cannot prepare a new one. Reload/navigation starts a new transient draft context.

## Composition and APIs

`MessageActionComponents.message_actions/1` is a sibling group of native buttons outside the conversation selection button. `ObservationComponents.session_conversation/1` now has an optional `:actions` slot receiving each normalized message. Existing callers remain unchanged unless they supply the slot. `PromptComponents.prompt_input/1` and attachment controls accept optional context/revision metadata for the host's scoped events; original callers keep their existing behavior.

`MessageActions.normalize/1` bounds and copies its fixed allowlist of IDs, role, time and text. `FollowupDraft.initial/0`, `prepare/3`, `decide/2`, and `form/3` manage local state; callers must still resolve canonical messages and validate their view context. Source/action revisions are monotonically bounded, not authentication credentials. `MESSAGE-ACTIONS.md` documents the rendering and hook contract.

Gallery variants default/operator/long each expose one message. The long variant uses the same server-owned synthetic text for display, copy, inspection and preparation. Gallery handlers reject IDs not shown by that specimen, unavailable/empty variants and event families the specimen does not expose. Native component stories are fixtures; stateful draft interactions are in the gallery and composed example.

No runtime dependency, font, image, icon asset or premium source was introduced. The implementation is original project MIT and reuses the existing free Petal prompt/button foundation. One small application clipboard hook is added to the shared browser bundle; the selected Petal hook set is unchanged.

## Review and evidence

Terra implemented message normalization, rendering and clipboard behavior; root integrated the draft owner; Sol independently reviewed and re-reviewed the fixes. Findings included stale replacement consent, inconsistent long gallery text, invisible inspection, overly broad gallery event scope and Unicode excerpt bounds. All are fixed with regressions. See `MESSAGE-ACTIONS-REVIEW.md`.

- **169 server tests, 0 failures**: all catalog variations/native stories, source resolution, visible-message restrictions, stale context/revision/confirmation rejection, draft preservation, local receipts, escaped text and Unicode byte limits.
- **15 new HTTP checks pass** for observed sessions, gallery variations, native stories and built assets. The existing 15 observation checks also pass.
- **Node clipboard stub checks pass** for success, denied/unavailable API, overlapping requests, update/destroy invalidation and cleanup. Existing resize adapter checks also pass.
- Shared CSS parses and contains message/draft/receipt rules; root and Storybook bundles contain MessageClipboard and register it before LiveSocket construction. Browser assertions and built scripts pass syntax checks.
- App CSS: **507,597 raw / 57,580 gzip bytes**. Shared browser bundle: **65,754 raw / 16,377 gzip bytes**. No browser performance benchmark was run.
- Offline preview: **226 actual Phoenix-rendered routes/variations**. Clipboard/server/replay/resize action controls are disabled; native manual-text disclosure is available.

Browser access remains unavailable following the prior policy denial; no alternate surface was attempted. There are no new screenshots or successful browser clipboard/focus/accessibility/mobile/reconnect results. Source and stub checks do not establish those behaviors. Existing dependency warnings from MDEx and optional Petal QR support remain.

## Next

Connect one authorized read-only harness session and durable cursor recovery, verify browser/accessibility behavior, then build actual action contracts for retry/fork/steering. Broader rich response/Markdown rendering should reuse an audited existing renderer with explicit output safety and streaming tests. The current plain-text and local-preview boundaries remain explicit.
