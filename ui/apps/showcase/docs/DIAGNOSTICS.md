# Diagnostics

`test_results` and `stack_trace` display caller-provided data. They do not run tests, inspect files, fetch URLs, or verify the truth of a result. The layouts are original HEEx implementations inspired by the disclosures and error/frame organization in shadcn AI Elements Test Results and Stack Trace; no React implementation was copied.

## Test results

Pass `id` and `data: %{suites: [%{id: ..., name: ..., tests: [%{id: ..., name: ..., status: :passed, duration: ..., error: ...}]}]}`. Status is one of `:passed`, `:failed`, `:skipped`, `:running`, or `:unknown`. Failed takes precedence, followed by running; incomplete, empty, unknown, or mixed passed/skipped sets are unknown. Counts include only accepted tests. Native disclosures expose test details. `filter` defaults to `"all"`; set `filter_event` to a LiveView event and update the filter using `Diagnostics.test_filter(data, current, params)`.

## Stack trace

Pass `id`, `data: %{error: ..., frames: [%{id: ..., function: ..., file: ..., line: ..., snippet: ..., framework: false}]}`, and optionally `selected_frame`. File and snippet are display strings only. Framework frames are grouped in a closed disclosure. Set `select_event` to a LiveView event and update selection with `Diagnostics.select_frame(data, current, params)`; unknown values retain the current valid selection. Supplied snippets are escaped.

Both normalizers cap each list at 40 candidates, reject missing, duplicate, oversized, or invalid IDs, and bound text input before processing. The notice indicates dropped or malformed records. No dynamic atoms or client hooks are needed. Buttons without events are disabled; a host must wire the events to make them interactive.
