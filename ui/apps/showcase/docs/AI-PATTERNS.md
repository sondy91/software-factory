# AI pattern batch — v0.10.0

Historical batch record. Current v0.11 is documented in FACTORY-CONTROLS.md.

Eight additional component prototypes and a composed AI review workbench extend the factory library. Current inventory: **36 component prototypes, 4 composition prototypes, and 6 planned component entries** (46 registry entries). Native PhoenixStorybook has **42 stories/examples**. Ready remains zero.

| Component | Implemented behavior | Reference |
| --- | --- | --- |
| Test results | Suite/test disclosures, outcome counts, filters and escaped failure details | shadcn AI Elements Test Results |
| Stack trace | Application/framework frame groups, server selection, supplied source snippet | shadcn AI Elements Stack Trace |
| Sources | Native disclosures for source excerpts, paths and provenance | shadcn AI Elements Sources |
| Inline citation | Keyboard/click citation disclosure in normal flow | shadcn AI Elements Inline Citation |
| Checkpoint | Review/confirm, revision check, one-shot demo turn restore and receipt | shadcn AI Elements Checkpoint |
| Suggestions | Known enabled prompt chips that prefill without submitting | shadcn AI Elements Suggestion |
| Prompt input | Continuous border, focus treatment, model choice, search preview, local receipts | Free AI Canvas Glass AI Composer and shadcn Prompt Input |
| Attachment chips | Add/remove known sample references | shadcn Attachment / prompt context patterns |

## Use the workbench

Open `/workbench`, `/gallery/ai_workbench` or `/storybook/examples/ai_workbench`. The new screen combines diagnostics, evidence, a demo conversation, checkpoints, suggestions and the composer. Individual components and their variants are in the gallery and Storybook. The factory page links to the workbench.

Diagnostics and source records are illustrative caller claims, not live execution results. The conversation has its own local turn list. Restore trims only that list, after review and matching revision. Choosing a suggestion remounts the form with that text; it does not send. Send records a bounded local receipt, clears the draft and sample references, and runs no model, tool, web search or repository action. Enter retains native newline behavior. Remount can move focus; browser focus behavior is not verified.

Attachments are deliberately labeled sample context. There is no file upload or download. Source file paths and stack frames are labels, never filesystem operations. Only complete exact allowlisted internal source paths become links; truncation never grants navigation. Test summaries treat empty/incomplete suites conservatively and do not hide them behind other passing tests.

No new Hex/npm package or JavaScript hook is added. Petal buttons and the existing Heroicons arrow are reused. CSS uses shared neutral light/dark tokens and reduced-motion rules. See DIAGNOSTICS.md, EVIDENCE.md, TURNS.md and PROMPT.md for contracts, bounds and events.

## Research and license decision

Public documentation and implementation examples were inspected for the shadcn patterns; AI Canvas's public Glass AI Composer description and interaction specification were inspected. These are independent Phoenix implementations, not copied React source or exact API-compatible ports. Existing public MIT license snapshots remain in research/. AI Canvas's signed-out registry may supply a placeholder; no account or premium-source access was required for this independent implementation.

AI Canvas states that the free component is MIT, but its icons have separate license terms. No AI Canvas icon, image, background, font, premium code or design-system source is included. The adaptation uses a native model select and sample reference chips rather than the original model pills and image-upload behavior. Motion is ordinary CSS focus/transition behavior with reduced-motion support; React and Motion are not dependencies.

See REFERENCE-COVERAGE.md for exact coverage and remaining gaps. Six planned gallery cards make the next substantial work visible: structured clarifications, advanced tables, responsive navigation, menus/popovers, resizable workspaces, and bounded streamed responses. This batch does not claim either upstream catalog is complete.

## Independent review and validation

Terra implemented the four component pairs. Sol independently reviewed the new modules and integrated workbench, identified URL-normalization, aggregation, theme-token, disclosure clipping and copied-text issues, and re-reviewed fixes. See AI-PATTERNS-REVIEW.md. No outstanding reported P2/P3 finding remains in that scope.

The current full server suite passes **103 tests, 0 failures**. It exercises conservative aggregates, filters, safe links, malformed/oversized data, detached binary storage, checkpoint stale/replay/readonly guards, forged suggestions, composer policy, local receipts, gallery variants and native Storybook rendering. Existing upstream MDEx typing and optional QR encoder warnings remain; new callback annotations were added instead of suppressing project warnings.

The current browser preview could not be opened: initial local navigation was refused, and the browser policy then denied page observation. No alternate browser route was used to bypass that denial. Earlier batches also encountered Chromium Unix-socket restrictions. Browser screenshots, live keyboard/focus behavior, responsive rendering, reduced-motion rendering and visual regression remain unverified. The supplied expanded browser script is syntax-checked only.

The offline preview contains actual Phoenix-rendered appearance snapshots. Its local navigation/variation/theme helpers are not evidence of LiveView behavior, and server actions are disabled. Full browser validation and authenticated durable harness integration remain release gates. Host callers must also supply proper BEAM lists to Turns/Prompt; the reviewer documents that low-priority normalization limit.

### Final artifact evidence

- **187** actual Phoenix-rendered route/variation snapshots, plus **42** native Storybook stories/examples validated by the server suite.
- **23 HTTP checks** pass for workbench, gallery states, planned entries, native stories and built CSS (`evidence/ai-pattern-http-smoke.txt`).
- CSS parsing and browser/preview-script syntax checks pass; no unresolved Tailwind directives. These are not browser interaction results.
- App CSS: **414,975 raw / 48,896 gzip bytes**. Existing Petal JS remains **46,741 raw / 11,511 gzip bytes**. No browser performance benchmark was run.

The source archive includes API docs, the review report, source hashes, test evidence, native Storybook, a reference-coverage manifest and a supplied but unpassed browser suite.
