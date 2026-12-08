# Factory v0.8 independent implementation review

Reviewer: GPT-6.1 Sol. Scope: the six factory components, composed FactoryLive,
state adapters, integration, CSS, and pinned Petal command, combo box, progress,
and toast source. This was a read-only implementation review; only this report
was written. Compilation and test execution belong to the integrating agent.

## Findings and disposition

| Priority | Location | Finding | Disposition |
| --- | --- | --- | --- |
| P2 | `lib/liveforge_web/insight_components.ex`, `context_metrics/1` | Rounded percentage suppressed warnings for small overruns, such as 128001 used out of 128000. | Fixed and re-reviewed: raw `used > capacity` now drives warning and styling; rounding is display-only. Boundary regression added. |
| P2 | `lib/liveforge/monitoring.ex`, `text/3` | A grapheme-only limit retained arbitrarily large combining-mark payloads and did not reject invalid UTF-8. | Fixed and re-reviewed: valid UTF-8 prefix is byte-bounded before grapheme slicing. Combining-mark and malformed UTF-8 regressions added. |
| P2 | `lib/liveforge/monitoring.ex`, `normalize_entries/1` | Duplicate or truncated IDs made row actions target the first matching notification or dismiss several entries. | Fixed and re-reviewed: IDs must be nonempty valid UTF-8, at most 80 bytes, are never truncated, and duplicates retain the first entry. Collision regression added. |
| P2 | `lib/liveforge_web/monitoring_components.ex:18`, `notify/2` | Stricter normalization could return an empty list for a missing/invalid ID; dereferencing the first entry then crashed. | Fixed and re-reviewed: explicit empty-list branch returns the unchanged socket. |

## Additional checks

Exact route allowlists and server-side model/readonly validation are present.
HEEx escapes rendered caller content. Pinned Petal toast source escapes dynamic
HTML content and action payload attributes. Disabled command rows are skipped
by upstream keyboard navigation and unavailable commands are rejected by the
server. Progress bars receive accessible names. Unknown metrics remain unknown.

The named native command dialog preserves the pinned Petal hook structure.
Native field errors now have IDs and associations. The combo box adapter maps
error metadata to its visible input on mount and update. These changes were
reviewed against source, not exercised in a browser.

## Verification limits

No compile or test commands were run by this reviewer while integration
validation was in progress. Regression test source was inspected; final test
results must be taken from the integration validation record. Chromium launch
remains blocked by the existing Unix socket `Operation not permitted` error.
Keyboard behavior, focus restoration, live announcements, visual contrast,
responsive layout, and theme rendering therefore remain browser-unverified.
All four findings are resolved on source re-review. No remaining concrete
implementation defect was identified in the reviewed scope. Final release
validation remains dependent on integration checks and the browser limits above.
