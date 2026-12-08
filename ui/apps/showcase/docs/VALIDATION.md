# Validation evidence

## Executed successfully

- Elixir 1.18.3 / Erlang OTP 27 provisioned from official Debian packages into a temporary local runtime.
- Phoenix 1.8.16 and LiveView 1.2.13 stable versions checked through official Hex APIs.
- All vendored dependencies and application compiled; application HEEx compiled.
- `mix test`: **4 tests, 0 failures**. Covers console/gallery HTTP rendering and unique IDs, HTML escaping, one-shot decisions and denial behavior, PubSub progress/retention/ID stability, snapshot recovery by a new subscriber, and bounded/trimmed messages.
- HTTP smoke request to actual Bandit server: **PASS**, full HEEx page with a LiveView session. This is separate from Plug.Test endpoint rendering.
- JavaScript syntax checks on application hooks and browser test script passed.
- Basecoat reference dialog actually exercised in cloud browser: open focuses Name; Escape closes and restores trigger focus.

Raw output: `evidence/server-tests.txt`, `evidence/http-smoke.txt`.

## Not executed / not proven

The application browser suite could not run. Chromium failed creating a Unix-domain socket (`Operation not permitted`). The cloud browser could not connect to the isolated local server; it also disallows local file URLs. No successful browser screenshot or visual regression baseline of this application was produced. We did not work around those browser restrictions.

The included `scripts/browser.cjs` is executable test code, **not passing evidence**. It checks live log updates, dialog initial focus and Tab containment, Escape focus return, approval acknowledgement, escaped chat, themes, reconnect snapshot, gallery variants, 390px overflow and reduced motion. It writes screenshots only after it runs. Its execution on a normal local setup remains a release gate. No axe or manual screen-reader audit, cross-browser QA, measured contrast audit, visual regression comparison, or server load benchmark was completed.

`appearance-preview.html` is a standalone offline HTML rendering of the real HEEx output with inline CSS and limited preview controls. It is not a working LiveView connection and does not prove live behavior. Server action controls are disabled. It gives a useful visual review artifact until the app can be run normally.

## Known prototype limitations

- Shared global sample run; no user isolation/authentication or real agent/tool/GitHub execution.
- Run snapshot survives websocket remount through a GenServer; not durable across server restarts. Conversation is per-LiveView and resets on remount.
- Chat supports bounded message submission; real model token streaming is deferred.
- Approval dialog content is static and ignored by patches; production requests need a dynamic content lifecycle plus persistent authorization/audit.
- No full terminal emulator, diff renderer, data grid or chart engine included.
- Theme APIs, global attributes, spacing scales and accessible component states need hardening before public distribution.
- Seven domain components demonstrate feasibility; this is not a production-ready replacement for a general UI foundation.


## Catalog iteration (14 November 2026)

The current gallery replaces the initial seven-component arrangement with a registry-driven catalog: 23 entries (7 component prototypes, 1 existing composition, 15 planned entries), filters, individual specimen variations, contracts, and readiness/gap notes. The complete test suite now passes 10 tests; an actual HTTP request also passed for a catalog deep link and failed-state specimen. All 46 catalog/console page and variation fixtures rendered successfully. No browser interaction or screenshot validation is claimed. See `CATALOG.md` for scope and PhoenixStorybook findings.


## Storybook and session iteration

The current test suite passes 14 tests. PhoenixStorybook 1.5.0 is installed with 10 component stories and 2 compositions. New header/timeline/inspector components render in both surfaces; event selection is checked at the LiveView handler level. Native MDEx dependencies emit compile-time type warnings but tested pages render. Native binaries and ambiguous Font Awesome fonts are excluded from the source archive. Browser tests, screenshots, CSS scope/theme behavior and accessibility are still unverified. See STORYBOOK.md for details.


## Session explorer iteration 0.4

Current suite: **20 tests, 0 failures**. Explorer search, text/channel/event filter intersections, exact NDJSON export and unknown-record behavior are checked. All catalog variants and 14 native Storybook entries render; actual HTTP smoke results are in `evidence/explorer-http-smoke.txt`. The offline review artifact includes snapshot navigation into all four sessions. Browser integration, responsive appearance, focus, CSS scope/theme behavior and screenshots remain unverified.


## Source review and trace iteration 0.5

Current suite: **26 tests, 0 failures**. Code blocks, nested traces, changed-file navigation and before/after diffs render in the catalog, 18 Storybook entries and session fixture. Tests check source escaping/token preservation, diff counters and bounds, selection and correlation. All fixture variants are regenerated. Browser clipboard, focus, layout, disclosure/patch behavior and screenshots remain unverified. See REVIEW.md.


## Neutral theme and control polish 0.5.1

The 26-test server suite passes after introducing the server-rendered Lucide SVG subset. All 90 catalog/console/session fixtures are regenerated, including neutral defaults, chat SVGs and theme options. Native Storybook uses the same neutral token values. Browser checks now include control typography, select arrow padding and contiguous focus borders, composer focus containment, and inverted light/dark neutral primary colors. Chromium launch was attempted again and failed at Unix socket creation (`Operation not permitted`); the browser assertions and visual results remain unverified. See UI-POLISH.md.


## Petal foundation iteration 0.6

Current suite: **30 tests, 0 failures**. All 20 native Storybook stories/examples and catalog variations render. The free Petal package now supplies console buttons, chat composition and a foundation-control specimen. Added checks cover known-profile selection, demo isolation, escaped chat and targeted composer clearing. Shared stylesheets parse and JS syntax checks pass. New browser assertions are supplied but have not passed in this environment. See PETAL.md for exact scope, build dependencies, warnings and remaining browser QA.


## Session controls iteration 0.7

Current suite: **38 tests, 0 failures**. Revision-checked cancel/retry, bounded instructions and scoped one-shot permission decisions are exercised, including concurrent calls and remount recovery. Catalog/Storybook examples are isolated; the explorer uses node-local snapshots and PubSub. All 101 rendered page/variation snapshots are refreshed. Browser script assertions were extended but have not passed in this environment. See SESSION-CONTROLS.md for exact evidence and limits.


## Factory batch 0.8

Current suite: **59 tests, 0 failures**. Six additional factory component families and a composed /factory route are implemented. All 124 app/gallery/session snapshots and 29 native Storybook stories/examples render. Independent GPT-6.1 Sol review findings were fixed by GPT-6.1 Terra and re-reviewed. HTTP/CSS/JS checks pass; browser keyboard/focus/layout/screenshots remain unverified. See FACTORY.md and FACTORY-REVIEW.md.


## Delivery workflow 0.9

Current suite: **79 tests, 0 failures**. Task queue, run history, artifact browser and verification checks are integrated with session/attempt scoping at `/factory`, gallery and the native factory example. All 143 appearance snapshots and 33 native stories/examples render. Fifteen actual HTTP checks and CSS/JavaScript build checks pass. Terra fixed Sol’s resource-bound findings and Sol re-reviewed them as resolved. See WORKFLOW.md and WORKFLOW-REVIEW.md.

Chromium launch was attempted again and fails before page load with `socket() failed: Operation not permitted`. The expanded supplied browser script is syntax-checked only. There are no successful browser screenshots, layout/focus/a11y or visual regression results from this batch.


## AI pattern update 0.10

The v0.10 full server suite passes 103 tests with 0 failures, including all registry variants and native Storybook surfaces. Independent Sol review findings were fixed by Terra and re-reviewed. Browser navigation was refused and then denied by browser policy; no workaround was attempted. No browser or visual pass is claimed. See AI-PATTERNS.md for evidence.


## Factory controls update 0.11

Current suite: 126 server tests, 0 failures; 25 HTTP checks pass. Sol reviewed the four component families and integration; two table issues were fixed and re-reviewed. Browser policy remains a blocker; server callback and PubSub recovery tests are not browser/WebSocket reconnect evidence. See FACTORY-CONTROLS.md and FACTORY-CONTROLS-REVIEW.md.


## Interaction foundations update 0.12

Current suite: **140 server tests, 0 failures**. Fifteen new HTTP checks, the existing factory-control/AI-pattern HTTP checks and Node adapter regressions pass. All 48 native stories/examples render. The offline artifact has 210 actual Phoenix-rendered routes/variations. Sol independently reviewed and re-reviewed stale-context and pointer-cleanup fixes. Browser access remains unavailable; no browser, visual or accessibility pass is claimed. See INTERACTIONS.md and INTERACTIONS-REVIEW.md.


## Session observation update 0.13

Current suite: **155 server tests, 0 failures**. Fifteen new observation HTTP checks and the prior interaction HTTP checks pass. All 50 native stories/examples render; the offline artifact contains 220 real routes/variations. Independent Sol findings are fixed and re-reviewed. CSS parse/rule checks, Node resize adapter checks and JS syntax checks pass. No browser, screenshot, layout/accessibility or real reconnect pass is claimed. See OBSERVATION.md.


## Message actions update 0.14

**169 server tests, 0 failures**, 15 new HTTP checks and previous observation HTTP checks pass. Clipboard stub and resize adapter checks pass; shared CSS parses and required hooks/rules are included. All 51 native stories/examples render. The offline preview contains 226 real routes/variations. Independent Sol findings are fixed and re-reviewed. Browser clipboard/focus/accessibility/layout/reconnect and screenshots remain unverified. See FOLLOWUP.md and MESSAGE-ACTIONS-REVIEW.md.


## Rich response update 0.15

**180 server tests, 0 failures** and 15 new rich-response HTTP checks pass. Code-copy lifecycle, message clipboard and resize Node checks pass. All 52 native stories/examples render; the offline preview has 233 real routes/variations. Shared styles parse and scripts pass syntax checks. Sol findings are fixed and re-reviewed. Browser DOM/clipboard, visual/accessibility/mobile/reconnect verification and screenshots remain unperformed. See RICH-STREAMING.md.


## Darkhold entry update 0.16

**195 server tests, 0 failures**, 27 new HTTP checks and prior rich/observation checks pass. All 59 native stories/examples render. Theme lifecycle/storage/multiple-picker/declared-contrast Node checks pass, as do existing clipboard and resize checks. The offline artifact contains 263 actual rendered routes/variations. Independent review findings are fixed. No new browser visual/accessibility/mobile/reduced-motion/reconnect pass or screenshots are claimed. See DARKHOLD.md.

## v0.25 — foundation gap closure

- **298 ExUnit tests passed**, including 15 new foundation tests and all existing composed-screen regressions. Covers form adapter/error translation and password non-echo, numeric contracts, native mixed state, capacity semantics, date names/bounds, tree ownership, checked-menu semantics, settings/range/tag validation, bounded upload configuration, real multi-chunk SHA-256 receipts, icon assets, message/reset ownership and route ID uniqueness.
- **53 HTTP checks passed** for the 23 new gallery entries and their Storybook routes, foundation lab, compiled assets and existing consumers. These are rendered HTTP checks, not browser interactions.
- All **56 public primitive APIs** and their Storybook specimen files pass the generated source/registry audit.
- Seven new hook adapters pass lifecycle/ownership tests with DOM stubs; existing foundations, workspace, range and theme checks also pass.
- Tailwind/esbuild/Storybook asset build passed. Bundled selected-hook JS is approximately 82 KB uncompressed (before gzip); no runtime npm package was added. Petal's tree behavior is now included.
- Offline preview regenerated from **618 Phoenix-rendered routes/variations**. It disables live actions and uploads.
- Browser acceptance runner `scripts/foundations25-browser.cjs` syntax-checked only; **not executed**. No new screenshot evidence. Real file transfer/cancel, native date/number interactions, focus/keyboard, screen-reader, mobile/reduced-motion and reconnect acceptance remain pending.

Reproduce server and hook checks:

```sh
mix test
node scripts/foundation-extensions-check.cjs
node scripts/foundation-hooks-check.cjs
node scripts/workspace-hooks-check.cjs
node scripts/range-hook-check.cjs
node scripts/theme-check.cjs
python scripts/audit_foundations.py
sh scripts/build-assets.sh
python scripts/check_foundations25_http.py
```

The authoring environment required restoring its compatible Elixir/OTP executable paths and installing checksum-verified Hex because temporary runtimes had been cleared. Existing MDEx typing warnings, Storybook redefinition warnings during dependency recompilation, and Petal's unused optional QR-code dependency warning remain upstream noise; no QR-code component was adopted. No new app compile warning remains.


## v0.26 package extraction

The 298-test showcase suite still passes against the path-dependent LiveforgeUI package. Three library-boundary tests and three independent consumer tests also pass; the consumer was rerun against an unpacked actual Hex archive. Shared package assets, API hashes, and 53 HTTP checks pass. See ../../../../docs/VALIDATION.md for the canonical evidence and constraints. Browser acceptance remains pending.
