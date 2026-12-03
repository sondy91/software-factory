# Code, trace and change review — version 0.5

This iteration adds four original Phoenix function components: `code_block/1`, `trace/1`, `file_tree/1`, and `diff_viewer/1`. All are in the catalog and PhoenixStorybook. The `/sessions/sf-142` fixture now combines trace inspection, changed-file navigation, unified diffs and source preview. Other fixture sessions have an explicit no-artifact state; no paths are opened on the server.

## Code block

The code block renders line numbers, highlighted lines, a filename/language header, local wrap toggle and clipboard feedback. Existing Makeup Elixir tokens provide server-side highlighting. Tokens are rendered as escaped HEEx text spans; the component never injects a highlighter's raw HTML. Other language labels, including JSON, intentionally use plain text. Clipboard text comes from a separate escaped textarea, excluding line numbers. Clipboard failure has live-region feedback and a manual-selection instruction. Browser clipboard behavior is not verified here.

Previews are capped at 100,000 characters, with a visible notice and copying limited to that preview. No new dependency or client editor runtime was added. Additional language grammars, efficient large-source rendering and cross-browser interaction checks remain future work.

## Trace

The Trace follows the shadcn pattern of compact, nested activity rows that expand into detail. Native `details`/`summary` provide disclosure behavior. Each row has a readable title/status, description, optional duration, stable identity and optional correlated event ID. Details compose a code block for textual payloads; an Inspect event button delegates selection to the owning LiveView. Timings are explicitly fixture data, not measurements or an OpenTelemetry backend integration.

This is an independent HEEx implementation of the documented interaction pattern; no React or proprietary component source was copied. It complements the chronological execution timeline. Native disclosure behavior under LiveView patches and large/deep trace histories still require browser and integration work. Entries must have unique IDs and a finite children tree; production adapters should bound and validate incoming data.

## File navigation and diffs

File navigation groups fixture paths under native directory disclosures, with buttons for selection. It uses nested lists rather than claiming ARIA tree-widget keyboard semantics. Selection is by a known fixture ID; supplied filesystem paths are never read. The diff viewer uses Elixir's existing Myers difference implementation on before/after text, preserving old/new line numbers and added/removed/unchanged labels. It supports added, deleted, modified, unchanged, missing and binary states, and explicitly reports final-newline differences.

Diffs are limited to 2,000 lines per side. There is no arbitrary patch execution, binary renderer, merge/conflict editor, intraline highlighting or virtualization. Real artifacts and durable workspace storage remain unimplemented.

## Inventory and validation

The current catalog has 16 component prototypes, two composed examples and seven planned entries, totaling 25 entries. Native Storybook has 18 stories/examples. None is labeled production ready.

Twenty-six server-side tests pass. Tests cover token/source preservation, HTML escaping in visible and clipboard source, preview bounds, diff line counters/inserts/deletes/limits, fixture ID selection, trace/event correlation, all catalog variants, all Storybook routes, and existing session/export behavior. Actual HTTP smoke results and regenerated fixtures are recorded in evidence. Browser tests are supplied, but no successful screenshot, clipboard, focus, responsive-layout or disclosure/patch validation is claimed.

## References and licenses

- shadcn Trace: https://ui.shadcn.com/docs/components/base/trace
- shadcn Code Block: https://ui.shadcn.com/docs/components/base/code-block
- Makeup API: https://makeup.hexdocs.pm/Makeup.html

The UI and fixture code in this iteration is original MIT code. Existing Makeup lexer dependencies retain their recorded BSD-2-Clause notices; no new package, downloaded font, icon pack or image was introduced. Native dependency and Storybook font exclusions described in STORYBOOK.md still apply.
