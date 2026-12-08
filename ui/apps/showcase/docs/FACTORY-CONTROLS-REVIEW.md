# Factory controls v0.11 independent source review

Reviewer: Sol. Scope: the clarification questionnaire, operational data table and navigation sidebar, plain-text streaming response, simulator, host integration, styles, stories, registry metadata and regression-test source. Implementation was reviewed independently and read-only; only this report was written by the reviewer.

## Findings and disposition

| Priority | Location | Finding | Disposition |
| --- | --- | --- | --- |
| P2 | `lib/liveforge/operations.ex`, `page/2` | A caller-owned page beyond the new last page after rows shrink produced an empty slice and an impossible footer range. Event transitions clamped, but the render path did not. | Fixed and re-reviewed: count first, clamp to the last available page, rerun the slice, and preserve the public single-column sort state. A dataset-shrink regression is present. |
| P3 | `lib/liveforge_web/operation_components.ex`, `operations_table/1` | Upstream Petal chooses its visible empty message using structured filters only. A nonmatching quick search therefore displayed the unfiltered message while its count announcement described a failed search. | Fixed and re-reviewed: the wrapper now supplies a search-aware `:empty` slot. A search-specific empty-message regression is present. |

No unresolved concrete correctness or security defect was identified in the reviewed scope. Generated CSS initially predated the new table-family selection; the rebuilt selected stylesheet and app/Storybook outputs now contain data-table, table, pagination and skeleton rules. The rendered app and Storybook CSS also include both required numbered-pagination chevron icons.

## Source checks

The table uses the public MIT Petal 4.18 component, state and list engine in event mode. Its enabled search, sort, page and page-size controls do not require the `PetalDataTable` hook. Sort and search fields are fixed; page sizes and events are allowlisted. Rows are bounded, UTF-8 checked, detached from backing binaries, and deduplicated by strict IDs. Only the four known session IDs produce links; the separate sample queue items cannot navigate to invented sessions. Navigation destinations are fixed local routes and disclosures use native HTML.

The questionnaire owns no external state. Question and option counts, IDs, labels, answer bytes and selection counts are bounded. Retained strings are copied. Unknown question IDs, unknown choices, duplicate selections, stale identity/revision pairs and malformed answer maps are rejected. Submission and reset advance the revision; replayed submissions cannot replace a completed receipt. Server-owned read-only and disconnected flags guard both submission and reset. A missing multi-choice key is parsed as an empty selection, so clearing the last checkbox cannot retain an earlier selection. Labels, legends, required hints, text-field labels and error associations are present in source; HEEx escapes all question and answer text.

The response accumulator accepts only the next sequence for the current epoch and run ID, ignores duplicates, rejects gaps and stale runs, bounds fragment/retained bytes and chunk count, and copies retained binaries. Paused and terminal states preserve partial text and reject new fragments. Simulator actions cancel timers and replace an opaque token; queued ticks from before pause/reset cannot advance a newer state. The simulator has finite fixed fragments and is supervised after PubSub.

Workbench and the native Storybook example route actions through the shared integration helper. PubSub notifications are invalidations: handlers fetch the latest snapshot instead of trusting an older message cursor. Connected mounts recover the latest snapshot, repeated mounts avoid duplicate subscriptions, and static catalog variants do not follow broadcasts unless the user invokes simulator controls. Inactive catalog entries cannot send simulator actions. The Storybook example forwards `handle_info/2`; standalone stories retain fixture state.

The new source introduces no React runtime, provider SDK, paid component or account-gated source. Existing Petal and Heroicons MIT notices remain in their source trees. These controls remain bounded local prototypes: no authenticated harness execution, real provider streaming, durable persistence or production authorization is claimed.

## Verification limits

Regression source was inspected for row bounds, state transitions, rendering/escaping, sequence limits, timer invalidation and the six composed-host integration checks. The integrating agent owns compilation and final test execution; no competing Mix build or test suite was run by this reviewer. A standalone probe was not executed because the initial shell did not expose Elixir on PATH. Both reported defects were re-reviewed after their fixes landed.

No browser was launched or attempted. Keyboard behavior, focus after state changes, screen-reader announcements, responsive layout, visual contrast and theme rendering remain browser-unverified. Source semantics and generated CSS coverage do not establish browser or assistive-technology compatibility. Final validation results belong in the integration validation record.
