# Factory delivery workflow — v0.9.0

Historical batch record. Current v0.11 has 40 component prototypes, 4 compositions, 2 planned entries and 46 Storybook entries; see FACTORY-CONTROLS.md and REFERENCE-COVERAGE.md.

Four additional component families extend the factory workspace: task queue, run history, artifact browser, and verification checks. The catalog now has **28 component prototypes and 3 compositions**; native PhoenixStorybook has **33 stories/examples**. These remain prototypes.

| Component | Behavior | Foundation |
| --- | --- | --- |
| Task queue | Search/status filters, task selection, safe local session links, empty/no-results states | Original semantic HEEx table and free MIT Petal buttons |
| Run history | Attempt selection, outcome, commit, duration, native summary disclosures | Original HEEx and free MIT Petal buttons |
| Artifact browser | Inventory, selected metadata, escaped plain-text previews, empty/error/unknown states | Original HEEx; no file access or HTML rendering |
| Verification checks | Required/advisory results, missing results, blocked/checking/incomplete/passed summaries | Original HEEx and native disclosures |

## Composed workflow

Open `/factory`, `/gallery/factory_workspace`, or `/storybook/examples/factory_workspace`. Select a task, then an attempt. History is scoped by session; artifacts are scoped by both session and attempt. Switching to a queued session clears the previous session’s output rather than leaving stale previews visible. Filters preserve the selected context; the explicit selected-task label remains visible even when its row is filtered out. Unknown or foreign IDs preserve the current valid selection.

Checks come from explicit fictional snapshots keyed by session and attempt, never from assuming that a completed run passed verification. Session sf-142 has a running second attempt and a failed first attempt. The sf-144 worktree failure has no invented test results. Artifacts currently exist only for sf-142 attempt 2, and their text says the run is active and verification is pending.

The existing session explorer has independent historical fixtures and its own node-local intervention simulator. Its links do not claim to load this new workflow’s selected attempt. The workspace explains that boundary. Remounting the factory resets this socket-local workflow; it is not durable harness history. The unrelated sample-snapshot button still changes agents/context/monitoring only.

## Contracts and dependencies

See DELIVERY.md, ARTIFACTS.md, and VERIFICATION.md for attributes, events, bounds, and sample variants. `Liveforge.Workflow` coordinates only local data and validated selections; it does not execute commands, read paths, fetch URLs, call models, or publish anything. Callers must supply authorized, bounded snapshots in a real integration. A passed check summary is not permission to release.

No Hex/npm dependency or browser hook was added. The components use existing semantic tokens, neutral light/dark defaults, optional accents, responsive layouts and native controls/disclosures. Original code is MIT; reused Petal buttons remain under the already-preserved MIT notice. No premium source, fonts or images are used.

Individual Storybook component stories are fixture/variation previews. The factory Storybook example and gallery wire the actual LiveView handlers. The offline HTML contains real server-rendered appearance snapshots with server actions disabled; it cannot validate LiveView or hook behavior.

## Validation and review

GPT-6.1 Terra implemented the four component families. GPT-6.1 Sol independently reviewed them and their integration. See WORKFLOW-REVIEW.md for findings and resolution. Sol found and re-reviewed a resource-bound issue: oversized artifact/verification text was scanned before truncation, and accepted binary slices could retain large backing allocations. Terra fixed the processing bounds and copied normalized strings/IDs and selections, with regressions. No findings remain in the scoped source review.

Chromium was attempted again in this environment and failed before loading a page with `socket() failed: Operation not permitted`. No screenshots, keyboard/focus validation, contrast audit, mobile browser pass or visual regression pass is claimed. The supplied browser script now also checks task/attempt/artifact correlation, empty task filters, scoped verification states, and desktop/light/mobile factory snapshots; these assertions remain unexecuted here.

## Next priorities

1. Run the supplied browser suite and inspect actual desktop/mobile/light/dark/reduced-motion behavior.
2. Replace isolated fixtures with one authenticated event/snapshot adapter sharing session and attempt identity across the explorer, checks, artifacts and queue. Add durable reconnect cursors and authorized output access.
3. Add explicit live task scheduling/reordering only after the harness exposes those capabilities; the present queue is an inspection surface.
4. Expand verification to structured test failures and artifact downloads with bounded authorized storage access, then extract the reusable package.

### Final evidence

- **79 server tests, 0 failures**, including component bounds, escaping, required-check aggregation, task/attempt/artifact scoping, forged selections, gallery handlers and factory/Storybook integration.
- **143** actual Phoenix-rendered app/catalog/session snapshots regenerated for the offline preview; **33** native Storybook stories/examples render in the server suite.
- **15 HTTP checks** pass across the new gallery states, composed factory, native stories and built assets (`evidence/workflow-http-smoke.txt`).
- CSS parsing passes; all new families are included, no unresolved Tailwind directives. Browser/preview JavaScript syntax checks pass.
- `petal.js` remains **46,741 raw / 11,511 gzip bytes**. App CSS is **404,088 raw / 47,033 gzip bytes** (about 10 KB raw / 1.6 KB gzip over v0.8). No browser performance benchmark was run.

Full logs are in `evidence/server-tests.txt`, `evidence/catalog-render.txt`, `evidence/workflow-build-checks.txt`, and `evidence/asset-sizes.json`. Existing upstream MDEx and optional QR encoder warnings remain; no new application warning was suppressed.
