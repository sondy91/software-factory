# Foundation coverage audit (v0.26)

Local source, public API declarations, registry and specimen wiring; browser acceptance is not verified.

56 curated primitive entries; 132 total catalog entries. Choice extensions do not add primitive counts.

| Primitive | Public API | Specimen variants |
| --- | --- | --- |
| form_field | LiveforgeUI.InputComponents.input_field/1 | default, email, password, invalid, disabled, readonly |
| button | LiveforgeUI.BrandComponents.shared_button/1 | default, outline, ghost, danger, sm, md, lg, icon-only, loading, disabled |
| card | LiveforgeUI.CardComponents.card/1 | default, plain, compact, slots |
| textarea | LiveforgeUI.InputComponents.textarea_field/1 | default, invalid, disabled, readonly |
| select | LiveforgeUI.InputComponents.select_field/1 | default, invalid, disabled |
| checkbox | LiveforgeUI.InputComponents.checkbox_field/1 | default, checked, invalid, disabled |
| radio_group | LiveforgeUI.InputComponents.radio_group/1 | default, invalid, disabled |
| switch | LiveforgeUI.InputComponents.switch_field/1 | default, unchecked, invalid, disabled |
| combobox | LiveforgeUI.ChoiceComponents.combobox_field/1 | default, invalid, disabled, empty, multiple, multiple_empty, multiple_limit, multiple_disabled, remote, remote_disabled |
| dialog | LiveforgeUI.InteractiveComponents.dialog/1 | default, disabled |
| dropdown_menu | LiveforgeUI.InteractiveComponents.dropdown_menu/1 | default, disabled |
| popover | LiveforgeUI.InteractiveComponents.popover/1 | default, top, disabled |
| tooltip | LiveforgeUI.InteractiveComponents.tooltip/1 | default, bottom, disabled |
| tabs | LiveforgeUI.ChoiceComponents.tabs/1 | default, activity |
| accordion | LiveforgeUI.DisclosureComponents.accordion/1 | default, expanded, multiple, empty |
| badge | LiveforgeUI.DisplayComponents.badge/1 | default, solid, soft |
| avatar | LiveforgeUI.DisplayComponents.avatar/1 | default, image, fallback |
| separator | LiveforgeUI.DisplayComponents.separator/1 | default, vertical, semantic |
| progress | LiveforgeUI.DisplayComponents.progress/1 | default, zero, complete, indeterminate |
| skeleton | LiveforgeUI.DisplayComponents.skeleton/1 | default, circle, static |
| empty_state | LiveforgeUI.DisplayComponents.empty_state/1 | default, filtered, minimal |
| pagination | LiveforgeUI.DisplayComponents.pagination/1 | default, middle, last, single, large |
| alert | LiveforgeUI.StructureComponents.alert/1 | default, info, success, warning, danger |
| breadcrumb | LiveforgeUI.StructureComponents.breadcrumb/1 | default, single, long |
| toggle_group | LiveforgeUI.StructureComponents.toggle_group/1 | default, multiple, disabled, invalid |
| field_group | LiveforgeUI.StructureComponents.field_group/1 | default, disabled, invalid |
| scroll_area | LiveforgeUI.StructureComponents.scroll_area/1 | default, horizontal |
| table | LiveforgeUI.StructureComponents.table/1 | default, empty, wide |
| sheet | LiveforgeUI.StructureComponents.sheet/1 | default, left, bottom, disabled |
| alert_dialog | LiveforgeUI.ControlPrimitives.alert_dialog/1 | default, destructive, disabled |
| button_group | LiveforgeUI.ControlPrimitives.button_group/1 | default, vertical, disabled |
| input_group | LiveforgeUI.ControlPrimitives.input_group/1 | default, suffix, invalid, disabled, readonly |
| slider | LiveforgeUI.ControlPrimitives.slider/1 | default, minimum, maximum, disabled, invalid |
| collapsible | LiveforgeUI.UtilityPrimitives.collapsible/1 | default, open |
| copy_button | LiveforgeUI.UtilityPrimitives.copy_button/1 | default, disabled |
| keycap | LiveforgeUI.UtilityPrimitives.keycap/1 | default |
| meter | LiveforgeUI.UtilityPrimitives.meter/1 | default, full |
| relative_time | LiveforgeUI.UtilityPrimitives.relative_time/1 | default, future |
| toggle | LiveforgeUI.UtilityPrimitives.toggle/1 | default, pressed, disabled |
| toolbar | LiveforgeUI.UtilityPrimitives.toolbar/1 | default, vertical |
| sidebar | LiveforgeUI.UtilityPrimitives.sidebar/1 | default |
| command_menu | LiveforgeUI.UtilityPrimitives.command_menu/1 | default |
| context_menu | LiveforgeUI.UtilityPrimitives.context_menu/1 | default, disabled |
| resizable | LiveforgeUI.UtilityPrimitives.split_group/1 | default, vertical |
| toast | LiveforgeUI.UtilityPrimitives.toast_region/1 | default |
| tree_view | LiveforgeUI.UtilityPrimitives.tree_view/1 | default, empty |
| message | LiveforgeUI.UtilityPrimitives.message/1 | default, user |
| composer | LiveforgeUI.UtilityPrimitives.composer/1 | default, disabled |
| form_control | LiveforgeUI.FormPrimitives.form_control/1 | default, invalid |
| error_summary | LiveforgeUI.FormPrimitives.error_summary/1 | default, empty |
| number_input | LiveforgeUI.FormPrimitives.number_input/1 | default, decimal, disabled, readonly, invalid |
| password_input | LiveforgeUI.FormPrimitives.password_input/1 | default, disabled, invalid |
| date_field | LiveforgeUI.FormPrimitives.date_field/1 | default, time, disabled |
| date_range | LiveforgeUI.FormPrimitives.date_range/1 | default, invalid, disabled |
| tag_input | LiveforgeUI.FormPrimitives.tag_input/1 | default, empty |
| file_upload | LiveforgeUI.FormPrimitives.file_upload/1 | default |

Already available outside this curated count: theme_picker, brand_logo, loading_indicator. These are not missing implementation tasks. Other larger component patterns and compositions remain separate.

The audit checks callable declarations and source/specimen relationships. ExUnit additionally checks exported functions and exercises server rendering/events. DOM-stub hook tests and HTTP checks have their own evidence. None proves rendered browser focus, keyboard or screen-reader behavior.

Remaining: production adapters, nested submenus and optional advanced widgets; browser/reconnect/visual/accessibility acceptance. See FOUNDATION-COMPLETION.md. Existing source from a dependency is not counted as implemented API coverage.
