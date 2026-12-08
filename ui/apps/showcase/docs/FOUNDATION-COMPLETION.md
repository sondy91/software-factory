# Foundation gap closure — v0.25

The curated baseline now contains **56 primitive entries**: the prior 33 plus 23 standalone APIs. The catalog has **132 entries**: 119 component entries (56 primitives and 63 larger patterns) and 13 compositions. Storybook has **134 leaves**. Auxiliary parts within a family are not counted as separate primitives. This is prototype implementation coverage, not browser acceptance or exhaustive parity with every vendor.

## Added APIs and ownership

| Registry entry | API | Contract and initial scope |
| --- | --- | --- |
| collapsible | UtilityPrimitives.collapsible/1 | Native details; unique id, label, open, class, content slot. Server open is authoritative on patches. |
| copy_button | UtilityPrimitives.copy_button/1 | Literal text; async generation guard, success/error live region and manual fallback. No raw HTML. |
| keycap | UtilityPrimitives.keycap/1 | Native kbd with optional expanded accessible label. |
| meter | UtilityPrimitives.meter/1 | Native capacity semantics; numeric min/max validation and clamping. Distinct from progress. |
| relative_time | UtilityPrimitives.relative_time/1 | DateTime timestamp and caller-supplied now; ISO datetime/title. Caller controls clock and refresh. |
| toggle | UtilityPrimitives.toggle/1 | Pressed button with controlled boolean state; global phx-* bindings. |
| toolbar | UtilityPrimitives.toolbar/1 | Named horizontal/vertical toolbar. Arrow keys, Home/End, RTL and roving focus for enabled buttons/links. Do not insert text inputs as toolbar items. |
| sidebar | UtilityPrimitives.sidebar/1 | Generic aside/navigation with header/footer slots; sidebar_link/1 supplies aria-current. Caller supplies routes. Mobile shell remains a composition. |
| command_menu | UtilityPrimitives.command_menu/1 | Generic inline command/search list; command_item/1 accepts caller commands or links. Public Petal hook owns local filtering. Existing global command-dialog composition remains available. |
| context_menu | UtilityPrimitives.context_menu/1 | Public Petal trigger/keyboard/pointer behavior; generic menu_item, menu_separator, menu_group and menu_choice parts. |
| resizable | UtilityPrimitives.split_group/1 | split_panel/1 + split_handle/1 expose public Petal layout/constraints and linked separator semantics. Pointer cleanup/context reset retains the existing adapter. |
| toast | UtilityPrimitives.toast_region/1 | One mount per layout; notify/3 delegates server toast events. No extra npm runtime. |
| tree_view | UtilityPrimitives.tree_view/1 | Public Petal nested tree, single selection, keyboard behavior and optional lazy nodes. Dynamic trees must pass expanded and on_expand; caller validates ids/authorization. |
| message | UtilityPrimitives.message/1 | Petal message anatomy with avatar/actions slots; literal HEEx content, role user/assistant/system. |
| composer | UtilityPrimitives.composer/1 | Bordered textarea + action slot; caller wraps in a form and owns submit/draft behavior. Enter remains a newline. No nested form or implicit send. |
| form_control | FormPrimitives.form_control/1 | Phoenix.HTML.FormField adapter for input/textarea/select/checkbox/switch/radio; used_input? gating, explicit show_errors and injectable translation. |
| error_summary | FormPrimitives.error_summary/1 | Error list links focus named inputs; caller chooses submit timing. Required ids must be unique and suitable CSS selectors. |
| number_input | FormPrimitives.number_input/1 | Native input type=number with stepUp/stepDown buttons. Positive decimal step; bounds/disabled/readonly; native keyboard and submitted values preserved. |
| password_input | FormPrimitives.password_input/1 | Native password with reveal toggle; conceal on patch/teardown. Does not accept an initial password value. No auth backend or password manager replacement. |
| date_field | FormPrimitives.date_field/1 | Native date/time/datetime-local/month/week fields. Locale display is browser-owned; caller converts local date/time to an application timezone. |
| date_range | FormPrimitives.date_range/1 | Named from/to fields and reciprocal native bounds. Caller validates both ISO dates and their ordering server-side. No custom multi-month calendar yet. |
| tag_input | FormPrimitives.tag_input/1 | Controlled string list; caller add/remove events. IME guard and accepted-reply clearing preserve newer drafts; demo enforces uniqueness, 8 tags and 32 characters. |
| file_upload | FormPrimitives.file_upload/1 | LiveView UploadConfig input/drop target, progress/cancel/error rows. Caller provides allow_upload, form events, validation and storage. Nil upload produces an explicitly disabled gallery specimen. |

## Extensions and existing helpers

- Checkbox supports indeterminate=true through the native DOM property; the hidden false field and ordinary checkbox submission remain intact. The lab demonstrates a server-controlled select-all group.
- Checkable menu items have menuitemcheckbox/menuitemradio semantics; checked remains caller-owned and activation closes the menu. Related radio items belong in a named menu_group. Nested submenu behavior is not implemented in this batch.
- Icons.icon/1 now exposes a bounded `names/0` list of 25 retained Lucide/Heroicons icons, optional accessible labels, and explicit rejection of unsupported names. Tree folder/document/chevron SVG masks are included. Existing icon-only buttons still require a label.
- Phoenix.Component.link/1, native labels/legends, shared field help/error markup and sr-only utilities remain the base implementation. No extra link/visually-hidden runtime is needed.
- Brand logo, loading indicator and theme picker already existed outside the curated count.

## Composition reuse

Existing OverlayComponents context actions, WorkspaceComponents two-pane layout, MonitoringComponents toast integration, Components chat messages and DiagnosticComponents framework disclosure now use the generic APIs. Monitoring worker occupancy now uses a meter instead of completion-progress semantics. Other domain-specific traces, rich composers and file views can migrate incrementally where their contracts match; extraction does not erase their specialized behavior.

## Interactive lab

Run the Phoenix app and open **/foundations/lab**. It includes:

- Ecto changeset-backed settings, submit errors and an error summary;
- integer worker stepping, password visibility, native date-range validation and editable tags;
- a real LiveView upload configuration accepting 3 .txt/.md/.json files up to 1 MB each;
- upload progress/cancel and consumption into a bounded filename/byte-count/SHA-256 receipt; content is hashed then released through LiveView's temporary-file lifecycle, never published or added to a transcript;
- tree selection/expansion that survives sibling server patches;
- mixed select-all, pressed toggles, a keyboard toolbar and context-menu checkbox/radio items;
- a generic message/composer form that preserves newer drafts when a submit acknowledgement arrives;
- commands, copy fallback, server-pushed toasts and themes.

Upload limits here are demo configuration. Production callers need authenticated ownership, content handling appropriate to their application, durable storage policy and retry/resume semantics. Browser disconnect/reload can lose this session-local state and unconsumed uploads; no durable recovery is promised. Relative times use caller-supplied clocks. Tree nodes are data, not application navigation.

## Evidence and acceptance boundary

See VALIDATION.md for the final run. Server/render tests cover exported APIs, all catalog variants, unique IDs, form translation/validation, dates, selection ownership, tag bounds, upload configuration and actual multi-chunk receipt hashing. Node tests exercise seven local adapters with DOM stubs: stale copy completion/fallback, mixed-state patches, number bounds/readonly, password concealment, toolbar focus, tag IME/ack ownership and composer draft preservation. Builds, compiled asset checks, HTTP routes and generated snapshots are separate evidence.

**No browser or screenshot pass is claimed.** The file transfer from a real browser, native date/number widgets, keyboard and focus behavior under real patches, screen-reader announcements, mobile/forced-color/reduced-motion visuals and reconnect remain acceptance gates. scripts/foundations25-browser.cjs is a prepared manual runner, syntax-checked only. The offline preview is snapshots and disables actions that need the running app; it is not an upload or LiveView runtime.

## What remains, deliberately

| Capability | Status / reason |
| --- | --- |
| Required baseline rendering APIs | Implemented prototypes; acceptance gates above remain open. |
| Production search, persisted settings/messages, harness data and durable uploads/auth | Application adapters, not missing base rendering controls. |
| Nested submenus, hover cards and menubar/navigation-menu behavior | Optional next widget depth; only add after a concrete factory interaction requires it. |
| Swipe/drag drawer, decimal/multi-thumb slider, freeform rich editor | Existing sheet and integer slider do not claim these capabilities. |
| Sortable drag/drop, virtualization | Consider once board/log/table volume warrants it; include keyboard alternatives. |
| OTP, carousel, rating, color picker | No current baseline requirement. |

Do not introduce Radix React or multiple overlapping widget runtimes. Continue with the public MIT Petal code already vendored. PhiaUI and Doggo remain useful per-component implementation/accessibility references; none of their source was copied here. Floating UI DOM is conditional on a measured positioning gap. No commercial components, premium assets, new runtime npm dependencies or font files were added.
