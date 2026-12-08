# AI pattern batch independent source review — 0.10

Review date: 17 November 2026. This review followed the implementation of eight AI patterns and their workbench composition. The reviewer edited only this document and did not run a competing Mix build.

## Prioritized findings

### P2 — Display truncation could grant link permission

Status: resolved and independently rechecked with a standalone Elixir probe.

`Liveforge.Evidence.url/1` originally bounded display text before checking the exact navigation allowlist. An input consisting of `/gallery/plan` followed by an oversized grapheme could lose that final grapheme at the display byte budget and become an allowed path. Permission must derive from the complete original value, not its truncated label.

The implementation now compares the original bounded binary against exact allowed paths before truncation. Re-normalizing an existing URL record preserves a previous denial and cannot accept a caller-supplied `allowed: true` for a foreign destination. A standalone probe with `/gallery/plan` followed by `x` and 500 combining acute accents now produces `%{value: "/gallery/plan", allowed: false}`. A focused regression covers both first normalization and re-normalization.

### P2 — An empty suite could be hidden by passing tests elsewhere

Status: resolved and independently rechecked with a standalone Elixir probe.

`Liveforge.Diagnostics.test_results/1` originally flattened only test statuses when calculating its run status. A run containing one empty suite and one passing suite therefore reported passed even though the empty suite reported unknown. The run now aggregates suite statuses while counting accepted tests separately. A standalone probe returns unknown for that mixed run. Failure and running precedence remain intact; focused regressions cover the combination.

### P2 — Conversation text did not use the application's theme tokens

Status: resolved by source re-review; browser appearance remains unverified.

`assets/styles/turns.css` used undefined `--muted-foreground` and `--border` tokens, making its paragraph fallback a fixed `#64748b`. Against the default dark card `#111111`, this gives approximately 3.97:1 contrast for 13px body text. The stylesheet now uses the existing `--muted`, `--line`, and `--radius` tokens. The theme's muted color supplies sufficient mathematical contrast in the inspected dark and light palettes; this is not a browser or accessibility audit.

### P2 — Citation disclosure content can be clipped by its host card

Status: resolved by source re-review; browser appearance remains unverified.

`assets/styles/evidence.css` positions `.evidence-popover` absolutely, so opening the citation does not increase its containing card's layout height. The workbench places it inside `.card.workbench-explanation`, while the base `.card` rule has `overflow: hidden`. The gallery also places standalone citations inside `.card.specimen`. Longer disclosure content can therefore extend below and be clipped by the card. Keep the disclosure content in normal flow in these integrations, or otherwise give it a host that does not clip. The implementation now places disclosure content in normal flow at every viewport width, adds a maximum width, and keeps it within the host layout instead of relying on ancestor overflow exceptions. Actual rendering remains a browser validation item.

### P3 — A known composer error can retain its borrowed backing binary

Status: resolved by source re-review.

The allowed-error branch in `Liveforge.Prompt.normalize/1` returns the supplied binary unchanged. A matching sub-binary can therefore retain a larger parent allocation even though text, model IDs, attachment IDs, receipts, and most other normalized fields detach their accepted strings. The implementation now copies the accepted error with `:binary.copy/1`, matching the normalization rule used for other strings.

## Reviewed contracts

- Diagnostic lists, IDs, UTF-8, display fields, filters, and frame selection are bounded. IDs are matched exactly and never truncated; accepted IDs and display strings detach. Results are escaped and source snippets remain presentation data.
- Evidence selection accepts only current known IDs. Paths and provenance are labels. Only the exact internal path allowlist grants navigation; arbitrary URLs remain escaped text.
- Checkpoint confirmation requires a current reviewed checkpoint and matching revision. Confirmation increments the revision, clears pending state, and rejects replay. Read-only and disconnected state block transitions. The host must increment revision for external conversation edits, as documented.
- Suggestion selection resolves only known enabled server-owned suggestions. The workbench clears prior selection before trying an event, so a forged ID cannot replay a previously selected prompt. Selection prefills without submitting.
- Composer change and submit events carry draft text, model, and web flag together. Sample add/remove preserves the server draft. Known fictional models and sample IDs are enforced; receipts are bounded. Read-only and disconnected policy inputs are enforced by transitions, including suggestion prefills. Direct `prompt_action` events cannot request arbitrary prefills.
- Composer labels, error/help references, native disclosures, disabled controls, selected/pressed state, and visible focus rules are present. Successful submit and prefill remount the form to show server-owned text; the documented focus movement still needs browser review.
- Gallery, workbench, and Storybook compose the same function components and pure transitions. Registry inspection found 46 entries: 36 component prototypes, four composition prototypes, and six explicitly planned components. The story tree contains 42 files. No production, provider, authorization, file upload, web search, or harness integration claim is made.

## Scope and limits

Read-only inspection covered the five pure modules, four new component modules, WorkbenchLive, CatalogLive integration, StoryFixtures, registry entries, new styles and stories, API documentation, and focused unit/integration tests. Standalone pure-module probes exercised URL authorization after truncation, conservative aggregation, and malformed list behavior. Compilation and full test evidence belong to the integrating agent's validation run, not this review.

The implementation is an independent Phoenix adaptation of the described public patterns. This review found no React implementation, premium asset, or upstream icon copied into the new modules. It did not independently repeat upstream license research.

Low-priority robustness limit: Turns and Prompt still use `Enum.take/2` for state lists. Improper BEAM lists can raise before normalizing. Evidence now uses an explicit bounded list walker; a follow-up probe with `[%{id: "a"} | :bad]` preserved the accepted item and set `invalid: true`. Turns and Prompt probes still raise for improper tails. These are host-owned state inputs, not values accepted from JSON events, so this is not classified as a browser event vulnerability. Hosts should supply proper lists; future hardening can reuse the bounded list walker.

No browser execution, screenshots, focus round trip, live DOM patch behavior, responsive layout, disclosure clipping verification, screen-reader audit, or reconnect behavior was validated by this reviewer. Browser readiness remains open.
