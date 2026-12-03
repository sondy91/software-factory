# Reusable UI foundations

Version 0.19 extracts the first foundation set from the existing component library and reuses it in the larger examples.

| Primitive | Public function | Examples |
| --- | --- | --- |
| Button | BrandComponents.shared_button/1 | Primary, outline, ghost, danger, three sizes, named icon button, loading, disabled |
| Card | CardComponents.card/1 | Title and description, header and footer slots, plain and compact surfaces |
| Input | InputComponents.input_field/1 | Text, email, password, error, disabled and readonly |
| Textarea | InputComponents.textarea_field/1 | Placeholder, error, disabled, readonly, leading newlines |
| Native select | InputComponents.select_field/1 | Selected value, help, error, disabled |
| Checkbox | InputComponents.checkbox_field/1 | Checked, unchecked, error, disabled |
| Radio group | InputComponents.radio_group/1 | Selected choice, fieldset legend, help, error, disabled |
| Switch | InputComponents.switch_field/1 | On, off, error, disabled |

Open /foundations for the interactive control playground. The gallery has an individual entry and native Storybook variation for each primitive. The existing gallery key form_field now presents the shared input. Its old public BrandComponents.form_field/1 entry point forwards to InputComponents.input_field/1.

Each field requires a unique id, submitted name, and accessible label. Use label_hidden when the visible label belongs to an enclosing settings row. Values, checked states, errors, and form events remain caller-owned. Help and error text attach through aria-describedby. Controls accept native global attributes, with component-owned IDs, values, and accessibility associations. Select and radio options use {label, value} tuples. A checkbox or switch emits a hidden false value before its checked value, and both are disabled together. Textarea rendering preserves an initial newline in its supplied value.

Buttons keep the existing public Petal implementation and token bridge. An icon_only button requires a nonblank label. A loading button disables itself and exposes aria-busy. Cards accept global attributes, optional title and description, a heading level from 2 to 6, padding sizes, and header/content/footer slots.

~~~heex
<.input_field id="title" name="task[title]" label="Title"
  value={@values["title"]} error={@errors["title"]} required />

<.select_field id="profile" name="profile" label="Profile"
  options={[{"Balanced", "balanced"}, {"Fast", "fast"}]} value={@profile} />

<.card id="execution-profile" title="Execution profile">
  <p>Defaults for new tasks.</p>
  <:footer><.shared_button variant="outline">Configure</.shared_button></:footer>
</.card>
~~~

## Reused in existing components

| Consumer | Shared rendering |
| --- | --- |
| Login | Existing field wrapper now renders the shared input; buttons keep the shared Petal wrapper |
| Task intake | Shared inputs, textareas, and native selects |
| Settings | Shared input, native selects, switches, and buttons |
| Worker configuration | Shared inputs, native selects, and buttons |
| Session steering | Shared textarea, retaining the submitted name, ID, hook, hint, and reset behavior |
| Record detail and settings sections | Shared card surface, retaining their caller-facing slots and layout |

The CSS uses the existing semantic theme tokens. The field implementation owns its padding, error color, native select arrow spacing, and focus styles. Duplicated field and button styles were removed from consuming forms.

## Coverage and validation

The registry/foundations.json file records the first eight primitives and the remaining base-component batches. The main registry marks entries as primitive, pattern, or composition. A dependency's vendored source does not establish themed playground coverage. The aggregate catalog count includes patterns and screens.

Version 0.20 adds combobox, dialog, dropdown menu, popover, tooltip, tabs, and accordion. The next batch covers badges, avatars, separators, progress, skeletons, empty states, and pagination.

Server tests verify field semantics, preserved consumer submissions, checkbox serialization, standalone rendering, example state, accessibility attribute composition, and card/button contracts. Browser focus, mobile layout, and screen-reader verification remain pending. The offline preview supports native control edits and local current-value feedback. Form submissions and server validation require the running Phoenix application.

Version 0.19 passes 228 server tests and 23 HTTP checks. Both compiled stylesheets pass select-arrow and spacing checks. Independent source review findings for select arrows, worker error colors, and accessibility attribute forwarding were fixed. The offline preview contains 431 rendered routes and variations.


## Version 0.20: interactive foundations

There are now **15 primitive entries**, tracked independently of 63 larger component patterns and 13 compositions. The catalog has 91 entries and Storybook has 93 leaves, including two additional examples. All are prototypes; browser acceptance remains pending.

| Primitive | Public function | Ownership and interaction |
| --- | --- | --- |
| Combobox | ChoiceComponents.combobox_field/1 | Caller owns submitted value; public MIT Petal handles search, listbox navigation and native form validation |
| Dialog | InteractiveComponents.dialog/1 | Native modal dialog, Petal focus/close lifecycle, named title and caller footer/actions |
| Dropdown menu | InteractiveComponents.dropdown_menu/1 and dropdown_menu_item/1 | Button click/Enter/Space, ArrowDown/Up, Petal roving focus, Escape, outside dismissal; disabled items skipped |
| Popover | InteractiveComponents.popover/1 | Native auto popover with Petal positioning and caller-owned panel content |
| Tooltip | InteractiveComponents.tooltip/1 | Hover/focus text description; Escape dismisses until hover/focus ends; no interactive content |
| Tabs | ChoiceComponents.tabs/1 | Automatic activation with Left/Right/Home/End; optional on_change event; disabled tabs skipped |
| Accordion | DisclosureComponents.accordion/1 | Native details/summary; exclusive named group by default, multiple=true for independent sections |

Every repeated component needs a page-unique id. Tabs also require unique tab-slot ids within their group. Slot content is HEEx; dynamic text is escaped by Phoenix. Tooltip accepts plain descriptive text, while dialog, menu, popover, tabs and accordion accept caller content. Do not nest interactive elements in trigger slots: each trigger is already a button. Supply menu actions through dropdown_menu_item and keep content to menu items/separators. General dialog footer actions remain the caller's responsibility; close_dialog(id) dispatches a close intent without authorizing or executing a server action.

Combobox accepts the same label/help/error conventions as the native fields. Options use {label, value} pairs. The hidden select carries the submitted name; the visible input is the searchable combobox. Help, external descriptions, native required errors and server errors are merged by the hook after mount. Server errors remain caller-owned until a server update clears them. It currently exposes the single-selection searchable variant, not Petal's entire remote/multiple API.

Tabs keep local selection across unrelated patches and accept changes to the server-selected tab. Set on_change to a LiveView event name to receive %{"value" => tab_id}; validate the id in the caller. An explicit change to selected updates the visible panel; sending the same seed does not reset a local choice. All-disabled groups hide all panels. Accordion open attrs seed native state; changing the server's open attrs can replace local state. Named exclusive details groups require a supporting browser; older browsers may allow multiple open rows.

The model selector now uses combobox_field instead of duplicating its label/error wiring. The existing session-actions example now uses the generic popover while retaining its guarded events and visible heading. Other feature-specific confirmation/menu implementations remain compatible and can be migrated incrementally.

### JavaScript boundary and verification

No new npm runtime dependencies were added. The existing MIT Petal ComboBox, AlertDialog, ContextMenu and Popover hooks provide foundational behavior; small local adapters implement button activation, validation composition, patch reconciliation and tabs. Native dialog/popover APIs own modal containment and top-layer display; LiveView continues to own rendered content. None of these wrappers uses phx-update=ignore. Reconnect and focus under real patches still need browser acceptance.

236 server tests pass, including generic rendering contracts, form names, unique IDs, slot relationships, exclusive/multiple disclosure markup and caller tab-event validation. scripts/foundation-hooks-check.cjs passes lifecycle checks for disabled/nested/keyboard tabs, patch reconciliation, combobox validation links, menu activation/expanded state and tooltip dismissal/cleanup. These run with DOM stubs and do not validate actual browser focus, geometry or screen readers. npm run build succeeds, and 35 HTTP rendering checks pass across the new gallery variations, Storybook entries and playground. An independent source review found two validation/expanded-state defects; both were fixed and re-reviewed.

The offline preview renders all 15 foundation specimens. Hook-driven controls are disabled there and require the running Phoenix app. Native accordion disclosures remain usable. The offline preview includes 458 rendered routes and variations. No browser screenshots or browser interaction pass are claimed for this version.

## Version 0.21: display and page-navigation foundations

The playground now covers **22 primitives**. The catalog has 98 entries: 85 component entries (22 primitives and 63 larger patterns) and 13 compositions. Storybook has 100 leaves. These are prototype coverage counts; browser acceptance is still pending.

| Primitive | Public function in DisplayComponents | Contract |
| --- | --- | --- |
| Badge | badge/1 | Neutral by default; outline, solid and soft variants; sm/md; optional decorative dot and semantic tone. Label text carries the meaning. |
| Avatar | avatar/1 | Unique id, name, optional src, sm/md/lg and decorative mode. Initials remain visible while an image loads or fails. Blank names fall back to a named unknown identity. |
| Separator | separator/1 | Decorative horizontal line by default; semantic orientation via decorative=false; vertical lines need a flex/grid context or caller sizing. |
| Progress | progress/1 | Accessible label required. Numeric value clamps into 0..max; nil omits the value attribute for indeterminate state. max must be positive. |
| Skeleton | skeleton/1 | Public MIT Petal text/block/circle brick; pulse or none. Decorative only; caller owns group loading status and aria-busy. |
| Empty state | empty_state/1 | Unique id, title, optional description; icon, content and actions slots. A named section with caller-owned navigation/actions. |
| Pagination | pagination/1 | Public MIT Petal numbered window; page and total_pages normalize into a nonempty range. Native href path or on_change event with string page parameter; optional target. |

These render semantic HTML with the existing CSS tokens. Badge, skeleton and pagination reuse Petal's MIT implementation. Progress uses the native browser element; separator and empty-state markup extract existing display patterns. The avatar hook adds only image visibility and listener cleanup. No npm runtime dependency was added. The sample geometric avatar is original MIT project artwork, not an external portrait or licensed photo.

Avatars use eagerly loaded images so hiding an incomplete image does not interfere with a lazy-loading visibility threshold. Treat src as caller-owned: use local or approved assets and handle access control outside this component. The wrapper names meaningful images; decorative avatars are hidden from assistive technology when adjacent text already identifies the worker. Cached success, failure, source replacement and patch reconciliation are checked with an image stub, not a network/browser simulation.

Skeleton bricks never announce individually. Put a screen-reader loading label and aria-busy on the parent, and remove or replace that loading state when content arrives. Motion respects prefers-reduced-motion. Indeterminate progress communicates unknown completion and must not be presented as 0%. An empty dataset should render an empty state rather than infer record totals from total_pages=0.

Pagination is rendering-only: the caller retrieves records, validates page permissions and handles page events. The preview event rejects malformed and out-of-range page values. Petal's windowed algorithm keeps even the 10,000-page example small; no full page-number list is generated. Native gallery links preserve the selected variation and honor a page query parameter. Event-mode pagination updates the displayed page in both /foundations and the gallery; Storybook specimens use links to the running gallery.

Existing consumers now reuse the primitives: Components.status renders badge/1, agent_card renders shared avatar/1 and progress/1, and the session explorer renders empty_state/1. Their caller-facing domain APIs remain intact. Other feature-specific rendering can migrate incrementally.

Validation includes 249 passing server tests and 42 HTTP rendering/asset checks, covering escaping, avatar semantics, separator orientation, determinate/indeterminate progress, decorative skeletons, empty-state slots, page boundaries, windowing, event validation, native navigation and unique gallery IDs. Avatar lifecycle, existing interactive-hook and theme checks pass; asset build succeeds. Independent review caught and resolved an inert empty-state navigation action and a pending-image lazy-loading deadlock. Real-browser geometry, focus, responsive appearance, reconnect and screen-reader behavior remain unverified.

The offline artifact inlines the original geometric avatar and displays initials for unavailable avatar images. Native pagination requires the running application; the offline preview explains that requirement and supplies first/middle/last/single/large variation snapshots. Hook/server controls remain disabled there. The next foundation candidates are alert, breadcrumb, toggle group, field group, scroll area, semantic table and sheet.

The v0.21 offline artifact contains 489 Phoenix-rendered routes and variations.

## Version 0.22: application structure foundations

The playground now has **29 primitives**. Catalog totals are 105 entries: 92 component entries (29 primitives and 63 larger patterns), plus 13 compositions. PhoenixStorybook has 107 leaves. Coverage remains prototype-level, with browser acceptance outstanding.

| Primitive | Public function in StructureComponents | Contract |
| --- | --- | --- |
| Alert | alert/1 | Named inline text, optional decorative icon and actions. Neutral default; semantic tones. Announcement is quiet by default, with opt-in polite/status or assertive/alert. |
| Breadcrumb | breadcrumb/1 | Ordered {label, href_or_nil} list. Earlier items can link; the final item alone is the current page and does not link to itself. |
| Toggle group | toggle_group/1 | Segmented native radio choices for single selection, checkboxes for multiple selection. Unique id, submitted name, legend, help/error text, and inherited disabled state. |
| Field group | field_group/1 | Named fieldset with help/error description IDs, grouped content and native disabled inheritance. |
| Scroll area | scroll_area/1 | Native named region, tabindex=0, vertical/horizontal/both overflow and auto/sm/md/lg size. No custom scrollbar controller. |
| Table | table/1 | Native caption, column headers, optional row headers, typed alignment, empty-row colspan and per-column row slots. Uses the shared scroll area for horizontal overflow. |
| Sheet | sheet/1 | Edge-positioned modal at left/right/bottom. Delegates trigger, title, body, footer and close/focus lifecycle to the existing generic dialog. |

All require page-unique IDs where declared. Alerts use a static note by default so repeated server rendering does not create unsolicited live announcements. Select announcement urgency based on the actual user event, not the alert's color. Slot content is caller-owned HEEx and remains patchable.

Toggle groups intentionally expose native form choice semantics rather than an ARIA pressed-button toolbar. Single choices use InputComponents.radio_group; the browser owns radio-group keyboard behavior. Multiple choices use checkboxes and name[] serialization, including a hidden empty sentinel so clearing the last choice submits an empty selection. Treat the name attr as the base name, without a trailing []. Filter that sentinel and validate submitted values in the caller; the sample state normalizer does both. Field and multiple-toggle groups merge caller descriptions with help/error IDs and preserve caller aria-invalid when there is no error string. A disabled fieldset disables descendant form controls through native HTML inheritance.

Scroll containers retain native browser behavior. Label them meaningfully, make wide content intentionally wide, and choose size=auto for horizontal regions whose height should follow the content. The table composes this primitive; it does not implement selection, sorting, filtering, pagination or an ARIA grid. Add those behaviors in the caller or use the existing data-table pattern. The optional row_attrs callback returns native row attributes, keeping domain-specific selection styling outside the generic table.

Sheets reuse the existing native dialog plus public MIT Petal AlertDialog hook adapter. Escape, close intent, focus containment/restoration and patch reconciliation share that implementation. Sheet content is not an ignored DOM island. Entry/exit CSS uses the hook's closing class, and reduced-motion removes animation. Backdrop-click dismissal is not implemented. Caller footer buttons own their event/authorization behavior; use InteractiveComponents.close_dialog(id) when only a close intent is needed. Do not place another interactive control inside the trigger slot, which is already a button.

Consumer migrations:
- Execution settings use the shared field group and alert, retaining field names and event handlers.
- Factory directory pages render the generic breadcrumb with caller-owned paths.
- The task queue uses the generic table and scroll area, retaining row selection classes and existing action payloads.

260 server tests and 43 HTTP rendering checks pass. New tests cover escaping, announcement roles, current breadcrumb location, radio/checkbox names and clear-all serialization, disabled groups, description/invalid-state forwarding, caption/header semantics, row attributes, empty-table colspan, modal delegation and consumer reuse. Asset build, compiled style checks, existing hook lifecycle checks and theme checks pass. Source review identified an ARIA forwarding inconsistency; it was fixed and re-reviewed. No new JavaScript or npm runtime dependencies were added.

Browser focus, keyboard navigation under patches, screen readers, mobile layout, reconnect, and visual/reduced-motion rendering still require real-browser acceptance. No new browser screenshots are claimed. The offline preview supports native choice edits and scrolling, while modal/server event controls require the running app. Storybook and the gallery contain independent variants for all seven primitives.

Next priorities are alert dialog, button group, input group and slider. Multi-select, asynchronous combobox and numeric-stepper work are tracked as extensions rather than extra completed base primitives. Numeric input is already available via input_field(type="number").

The v0.22 offline preview contains 520 Phoenix-rendered routes and variations.

## Version 0.23: composed controls

The playground now covers **33 primitives**. The catalog has 109 entries: 96 components (33 primitives and 63 larger patterns), plus 13 compositions. Storybook has 111 leaves. This completes the five planned foundation batches; it does not mean every possible shadcn or AI component is implemented or browser-accepted.

| Primitive | Public function in ControlPrimitives | Contract |
| --- | --- | --- |
| Alert dialog | alert_dialog/1 | Public MIT Petal confirmation dialog; required title/description, caller JS confirm/cancel commands, optional shared-button opener and explicit destructive treatment. |
| Button group | button_group/1 | Named group of shared buttons, horizontal or vertical; ordinary native Tab order. Individual buttons own their action and disabled state. |
| Input group | input_group/1 | Shared input with optional prefix/suffix descriptions and an actions slot. Uses the existing field's name, value, label, help/error wiring and validation attributes. |
| Slider | slider/1 | Native single-thumb integer range with a label, help/error associations, positive step and min-anchored value normalization. A small hook updates visual feedback locally. |

The generic APIs live in ControlPrimitives, separately from ControlComponents, which continues to own the existing session intervention UI. The original session-control implementation remains intact. Existing execution-profile confirmation now uses the generic alert-dialog wrapper, retaining its confirm/cancel events. Execution settings use the button group and shared buttons, retaining form submission and reset events.

Alert dialogs deliberately differ from general dialogs: role=alertdialog, a consequence description, cancel-first focus, explicit confirm/cancel controls and no backdrop dismissal. Petal's existing hook handles Escape, focus return, patch state and exit timing. The wrapper opens the dialog through a direct JS dispatch on a shared button, so it needs no second trigger hook. trigger_disabled disables only that optional opener; it is not an authorization or decision-validity check. Callers must validate real decisions server-side. External openers can continue using the existing Petal open_alert_dialog helper.

Button groups provide action grouping, not a selected-value toolbar or radio group. Use toggle_group for segmented choices. Pass shared_button children to obtain the joined visual treatment, and label icon-only buttons individually using the existing button API.

Input groups extend InputComponents.input_field through leading/trailing slots. Plain inputs retain their original behavior. Affixes are display text, not part of the submitted value; they receive a screen-reader description in addition to the existing help/error and caller descriptions. The wrapper uses a native disabled fieldset, so disabled input groups also disable slotted native action buttons. Readonly prevents input edits while leaving actions usable. Actions remain caller-owned: use explicit button types and form events. Do not place nested forms or arbitrary block layouts in the inline action slot.

FieldAttributes.describe/4 centralizes repeated description-ID and invalid-state composition across the existing fields, field groups, multiple-choice groups and slider. Caller descriptions and caller aria-invalid survive when no error string is supplied. Input focus styling surrounds the entire adorned control, including prefix/suffix and actions.

The slider currently supports integer values/steps. Bounds require max>min and step>0; values clamp and round to the nearest valid step anchored at min. If max is not on that grid, the last valid value stays below max. The range element owns keyboard input and native value semantics. RangeInput only updates the fill CSS variable and decorative numeric label on input and after patches; it never assigns input.value or sends events. Form changes remain LiveView-owned. This avoids a server round trip for visible drag/keyboard feedback without a new npm runtime dependency.

273 server tests and 29 HTTP checks pass, covering modal delegation, named openers/actions, escaping, disabled/readonly group semantics, affix/help/error associations, slider step grids and bounds, sample event validation and existing consumer/session regressions. Range, existing interaction/avatar and theme hook checks pass with DOM stubs; asset build and compiled style checks pass. The JavaScript bundle increases by roughly 0.7 KB over v0.22 before compression. Independent source review found no remaining blockers after fixes. Real-browser keyboard, focus, mobile, reconnect and screen-reader acceptance remain pending.

A dedicated browser acceptance script is prepared at scripts/foundations23-browser.cjs for desktop/mobile cancel/confirm focus, native range keyboard changes and grouped input submission. Only its syntax was checked here; it has not run and is not evidence of browser correctness. Start the Phoenix app and run that script in an unrestricted browser environment. Existing browser release gates still apply.

The offline preview keeps native input/range editing and local visual feedback. Modal and server actions require the running app and remain disabled offline. The next work is a coverage audit and browser acceptance, followed by the tracked multiple/async combobox and numeric-stepper extensions. Missing advanced patterns should remain explicit rather than counted as complete because their upstream source is vendored.

The v0.23 offline preview contains 540 Phoenix-rendered routes and variations.

## Version 0.24: audited choice capabilities

The shared combobox now exposes multiple selection and asynchronous lookup. These extend an existing primitive: the curated count stays **33**, the catalog stays at **109 entries**, and Storybook stays at **111 leaves**. Six new combobox variations and a Choice capabilities section in /foundations demonstrate the extensions.

| Option | Contract |
| --- | --- |
| multiple | Boolean; native select name gains [] once; values are a list in chosen order. A hidden blank sentinel makes clear-all submit a value. |
| max_items | Positive integer or nil. Client cap disables unchosen options; caller validates the submitted list and limit independently. |
| remote_event | LiveView event name. Typing is debounced by the existing Petal hook and sends the trimmed query as a string. |
| remote_target | Optional LiveView/LiveComponent event target, passed through to the existing transport API. |
| search_timeout | 500–60000 ms, default 8000; bounds the client wait for a reply. |
| loading_label | Localizable loading copy; existing no_results_text controls the empty-search message. |

```heex
<.combobox_field id="channels" name="settings[channels]" label="Output channels"
  options={[{"Stdout", "stdout"}, {"Stderr", "stderr"}, {"Events", "events"}]}
  value={@channels} multiple max_items={3} />

<.combobox_field id="worker" name="settings[worker]" label="Assigned worker"
  value={@worker_id} options={@selected_worker_options}
  remote_event="find_workers" />
```

Reply with %{results: [%{text: label, value: id}]} or %{error: message, results: []}. The demo handler returns {:reply, ChoiceDemo.search(term), socket}. Its source is a bounded local fixture; production callers provide authorized data lookups. The event handler runs in the LiveView event process, so keep queries bounded. Long-running provider calls need a separate task/cancellation design; that integration is not part of this prototype.

Remote options are transient browser-owned rows. After a selection, the caller must retain the selected {label, id} record in options on every patch. The example resolves selected IDs from its full local catalog, independently of the current search result page. Validate submitted IDs server-side. Change the component ID when changing search scope/tenant identity, or change the event/target, so old in-flight data cannot be confused with a new resource context.

Petal still owns keyboard choice behavior, chip reconciliation, cap enforcement and the debounce sequence. The local adapter adds request identity/lifetime checks, bounded response parsing, timeout/rejection feedback and disconnect/teardown cancellation. Late replies cannot update a superseded query, changed target/event, disabled control or destroyed hook. Reconnection clears the transport error; the user can search again. The adapter caps rendered results at 50, rejects oversized IDs without changing their identity, deduplicates IDs and uses the upstream textContent renderer for labels.

The select and caller value remain server-owned. The chip row and remote listbox use the existing Petal phx-update=ignore boundaries; a small ignored status node holds browser-owned search feedback. Labels, help/error text and the surrounding component remain patchable. This deliberate DOM split avoids competing writers. Native disabled fieldset inheritance also disables chip-removal buttons and the empty sentinel. Strip the blank sentinel in the caller and validate allowed values/counts; the sample normalizer preserves choice order, removes duplicates/unknowns and caps at three.

For the remote example, search auth or test; zzzz produces no results and offline produces a recoverable fixture error. The selected worker survives unrelated form changes within the current view. Demo form state initializes on a new LiveView mount; persistent recovery belongs to the application.

### Coverage audit and evidence

scripts/audit_foundations.py verifies all 33 declared public APIs against their source/module declarations and Storybook specimens. ExUnit also verifies exported functions. The generated registry/foundation-audit.json and docs/FOUNDATION-AUDIT.md separate curated primitives, extensions, already-existing generic components and release gaps. Logo, loading indicator and theme picker already exist outside the curated primitive count; they are not new missing tasks. This is a local implementation audit, with retained reference research, and does not assert complete coverage of a vendor's current catalog.

283 server tests and 11 HTTP checks pass. New tests cover array names, ordered chips, clear-all, disabled inheritance, selected-record persistence, raw reply transport, query/result limits, error recovery and callable API metadata. Request-lifecycle tests cover stale replies, timeout/late reply, target/config changes, promise rejection, disconnect/reconnect and destruction using DOM/timer stubs. Existing field, range, tab, dialog, avatar and theme checks still pass. Build and compiled styles pass. The minified Petal/adapter bundle is about 73.3 KB before compression; no new npm runtime dependency was added.

scripts/foundations24-browser.cjs is prepared and syntax-checked but unexecuted. It covers chip clearing across patches and remote empty/error/retry/selection behavior at desktop/mobile widths. Browser keyboard, real reconnect, responsive visual, screen-reader and patch acceptance remain open. No new screenshots or browser pass are claimed. The offline artifact shows chip/selected-value fixtures; actual search and selection hooks require the running app and remain disabled there. Numeric stepper remains a tracked extension gap.

The v0.24 offline preview contains 546 Phoenix-rendered routes and variations.

Client cancellation clears timers and ignores late replies. Queries already running in the LiveView event process continue; production server-task cancellation remains application work.

## Version 0.25: closing the audited baseline gaps

23 additional generic APIs bring the curated count to **56**, with 132 catalog entries and 134 Storybook leaves. `docs/FOUNDATION-COMPLETION.md` lists every contract, ownership boundary, existing composition migration and remaining optional capability. Numeric stepper, form integration, date/time/range, password reveal, indeterminate selection, editable tags, tree and real LiveView upload rendering now have prototype implementations. `/foundations/lab` exercises real server events and session-local file receipts. The registry metadata derives exported attributes/slots from compiled Phoenix components.

This is implementation coverage, not a declaration that every vendor widget or production adapter exists. Browser, visual, keyboard/focus, actual browser-upload and reconnect acceptance remain unverified. No screenshots are claimed in this batch.


## v0.26 dependency-backed showcase

All 56 curated primitive APIs now live in packages/liveforge_ui under the LiveforgeUI namespace. This application imports the package; its gallery, Storybook and offline preview are consumers. Larger domain-specific patterns and fixtures remain in the showcase. The package has a separate independent Phoenix consumer and a verified Hex-build artifact. Component counts remain unchanged. See the monorepo docs/PACKAGING.md.
