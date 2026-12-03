# Workflow batch independent source review — 0.9

Reviewer: GPT-6.1 Sol. Review date: 15 November 2026. This review followed implementation and includes the integrated task/attempt/artifact correlation. Only this review document was edited by the reviewer.

## Prioritized findings

### P2 — Oversized text still incurs unbounded scanning and artifact previews retain the original binary

Status: resolved after implementation fixes and two independent re-review passes. No outstanding findings remain in the reviewed scope.

Locations: `lib/liveforge/artifacts.ex`, `text/3` (lines 140–145 at review); `lib/liveforge/verification.ex`, `text/4` (lines 89–102 at review).

Both helpers call `String.valid?/1` on the complete caller-supplied binary before applying the display byte cap. Work therefore grows with the original text length, despite the bounded display contract. Artifact normalization also returns a sliced sub-binary without copying it, retaining the original large backing allocation. A caller that retains only normalized data can still retain the full original preview.

A standalone Elixir probe, loading only the two pure modules, normalized an ASCII artifact preview of 20,000,000 bytes. The normalized preview had `byte_size/1 == 8_000`, but `:binary.referenced_byte_size/1 == 20_000_000`. A verification details probe took approximately 3.8 ms for 1 MB versus 51 ms for 20 MB; timing is illustrative rather than a performance benchmark. Verification's final iodata conversion copies its output, so the demonstrated backing-allocation retention applies to artifacts.

Enforce an explicit input byte ceiling before full UTF-8 or grapheme traversal, or define and process only a bounded prefix, and ensure returned artifact text owns bounded backing storage. Preserve an explicit policy for malformed UTF-8 and add regressions for the input ceiling and backing-byte size. Existing tests check displayed length, which does not detect this issue.

First re-review: artifact text now inspects only a bounded prefix, deliberately ignores bytes after that prefix, handles a split UTF-8 codepoint, and copies normalized strings and IDs. A repeated 20 MB probe returned an 8,000-byte preview with an 8,000-byte backing allocation. Verification now rejects text above 8,192 input bytes before UTF-8 traversal and continues copying displayed text through iodata conversion. The new tests exercise malformed text, oversized input and preview backing allocation.

The first follow-up probe used an 80-byte sub-binary borrowed from a 20 MB source and found the same retention class in delivery fields, verification IDs and selection return values. The final implementation copies accepted delivery text/IDs/session IDs, uses canonical status strings, copies verification check/required IDs, and returns detached canonical selections. New regressions exercise the 80-byte borrowed-ID case, including requested and retained selections. A four-byte borrowed-ID test alone would miss this case because the VM automatically copies such small slices.

Final independent standalone probes confirmed exact backing allocation sizes for delivery ID/title/session (80/120/80 bytes), verification check/required IDs (80/80), artifact ID/preview (80/8,000), and delivery/artifact requested/current selections (80 each). The 20 MB verification display fields fall back, and a forged foreign-session history selection leaves workflow state unchanged. The finding is resolved; no implementation files were changed by the reviewer.

## Reviewed contracts

- Delivery limits candidates before normalization, rejects invalid/duplicate/oversized IDs without shortening them, and validates session route identifiers. Delivery text applies a byte ceiling before string traversal.
- Workflow correlation scopes attempts to the selected task's session, scopes artifacts to that session and attempt number, and selects verification from explicit fictional session/attempt snapshots. A completed outcome does not manufacture successful checks. Queued/preparation-failure samples have no invented test results.
- Selections are checked against current data. Foreign history IDs cannot switch the composed view into another session, and unknown artifact IDs retain a valid current selection. Unsupported/malformed event shapes are ignored by the workflow transition fallback.
- Verification prevents a passed summary for missing, unknown, skipped, duplicate, invalid-ID, over-limit, or empty required data. Required failures take priority; advisory failures do not decide the required summary. Results remain caller claims and the UI explicitly disclaims release authorization.
- Artifact previews and metadata use HEEx text escaping. New modules do not read files, execute commands, expose downloads, or interpret preview markup. Artifact session links use a fixed local allowlist.
- Source contains labeled filter controls, table caption/header scopes, native buttons with pressed state, native disclosures, text status labels and visible focus styles. This is a source semantics check, not observed assistive-technology behavior.
- New delivery buttons reuse the existing public Petal dependency. Artifact/verification structures and styles are app-owned. No new third-party runtime, font, image or premium source was found in these scoped additions; existing upstream notices remain present. This is a scoped provenance inspection, not a full dependency audit.
- Gallery routes select the new fixtures; the composed factory and its native Storybook example use shared workflow handlers. Standalone component stories are appearance fixtures; their event-driven state changes are demonstrated in the gallery and composed example.

## Scope and limits

Read-only inspection covered `delivery.ex`, `artifacts.ex`, `verification.ex`, `workflow.ex`; their four component modules; FactoryLive/CatalogLive integration; StoryFixtures; the component registry; new delivery/artifact/verification stories; the factory story; related styles, documentation and tests. Targeted standalone pure-module probes were run. The reviewer did not run a competing full build or test suite while integration validation was ongoing; integration evidence is reported separately.

Browser launch was previously confirmed blocked by the environment's Unix-socket `Operation not permitted` restriction. No browser, visual, keyboard/focus, theme contrast, responsive layout, screen-reader, or accessibility audit pass is claimed. No agent harness, provider, persistence, authentication, real check execution, or release flow is connected or verified. This review supports continued prototype work, not a production-readiness claim.
