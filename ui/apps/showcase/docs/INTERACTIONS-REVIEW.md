# Interactions review — v0.12

Independent source review of the app-owned overlay/workspace components, state handlers, hooks, integration, CSS, stories, and the vendored Petal Components 4.18.0 context-menu, popover, and resizable contracts.

## Resolved finding

### P2 — Overlay revision checks did not survive catalog context changes

`lib/liveforge_web/catalog_live.ex:142` forwards `overlay_event` even when the active specimen is unrelated. `handle_params/3` reconstructs Workbench state on each catalog patch; `Liveforge.Overlays.attributes/2` always starts at revision zero with the fixed `sf-142` session identifier. Consequently an event from a previous specimen can pass both checks against replacement state.

Concrete reproduction: capture `{action: "pin", session_id: "sf-142", expected_revision: "0"}` from the default overlay; navigate to another catalog specimen; deliver that event. The hidden overlay state changes even though no overlay is active. Navigating into a replacement default overlay with revision zero likewise makes the old event valid again. The existing stale-event test only covers two transitions within one state lifetime.

Resolved in the reviewed follow-up: catalog dispatch rejects overlay events outside `overlay_primitives` and `ai_workbench`; a fresh bounded context token is assigned on Workbench mount and each catalog `handle_params/3`, emitted by both overlay action paths and the preference form, and validated alongside the revision. Integration regressions cover delayed actions after navigation and replacement of the same specimen. No external action was involved.

## Workspace context isolation

The same follow-up enriches resize commits with the group ID and current context token; resize/reset handlers require both to match the active group, and the client reset handler requires both too. Delayed commits and reset messages from old contexts are rejected. Host integration and Node adapter checks cover these paths.

The final follow-up also cancels an active pointer session when a same-ID group receives a new context token: it releases pointer capture and body cursor/selection state, suppresses the abandoned commit, and restores defaults. Same-token patches delegate to Petal and preserve live sizes. The Node regression verifies this context-change path as well as explicit reset cleanup.

## Positive checks

- Overlay normalization retains a fixed bounded state shape and typed action/preference allowlists; read-only, disconnected, empty and exhausted revision states reject mutation.
- Fixed application links and safe IDs avoid caller-provided navigation and selector input.
- Context-menu keyboard navigation, disabled-item skipping, focus return and top-layer ownership remain delegated to upstream Petal.
- The app-owned popover places its accessible name on the dialog and follows the positioning hook's trigger/panel contract.
- Workspace renders direct Petal panel/handle children with matching orientation, accessible separator name, controls and bounds. Its styles retain the same axis on narrow layouts.
- Petal's `updated()` reasserts its owned flex sizes and separator ARIA after patches. The reset adapter ends the pointer session, suppresses the pending drag commit, restores defaults and emits one final resize commit.
- Server resize validation accepts exactly two bounded numeric percentages totaling 100 within the documented rounding tolerance. Caller text and event names are bounded and detached before rendering.

## Verification and limits

Ran `mix test test/overlays_test.exs test/workspace_test.exs test/liveforge_web/interactions_test.exs`: **14 tests, 0 failures**. Ran `node scripts/workspace-hooks-check.cjs`: **passed**. The runtime reported existing MDEx typing and missing optional EQRCode warnings. No unresolved blocking source finding remains.

No browser or alternate browser surface was used. Native popover focus/light-dismiss behavior, actual LiveView DOM patch timing, pointer-capture ordering, visual contrast/layout, touch behavior and assistive-technology behavior remain unverified. Source inspection of upstream hook behavior does not replace those checks. No source files were modified by this review.
