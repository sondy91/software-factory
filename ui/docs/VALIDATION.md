# Packaging validation — v0.26

| Check | Result |
| --- | --- |
| Existing showcase suite | 298 tests passed after component imports moved to the library dependency. |
| Package API/boundary suite | 3 tests passed: generic import surface, 56 exported APIs, no fixture API/showcase references/application supervisor. |
| Independent Phoenix consumer | 3 tests passed: separate endpoint and LiveView, no loaded showcase modules, dependency-owned CSS/hooks served with exact byte comparisons. |
| Actual Hex artifact | Built with `mix hex.build`; unpacked outside the source package directory and recompiled/tested as the independent consumer's dependency. All 56 source hashes and asset/file allowlist checks passed. No publication. |
| Showcase HTTP | 53 checks passed across gallery, Storybook, foundation lab, assets and existing composed consumers. |
| Independent consumer HTTP | 3 checks passed for its endpoint and exact package CSS/hooks over HTTP, in addition to the 53 showcase checks. |
| Package asset boundary | Importable self-contained hook map, all CSS selectors scoped to `.liveforge-ui`, no factory control/composer receipt events in the bundle. Global animation/custom-property registrations retain their names. |
| API audit | All 56 source/API/Storybook specimen relationships passed. |
| Local hooks/themes | Existing foundation, resize, combobox request, range, avatar, copy/composer and theme lifecycle/contrast checks passed using DOM/timer stubs. |
| Browser/visual/accessibility | Not executed. No screenshot, real keyboard/focus, screen-reader, mobile/reduced-motion, browser upload or reconnect pass is claimed. |

These are 304 unique server tests across three scopes. The consumer suite was additionally rerun against the built artifact; that rerun is not counted as more unique tests. The prepared original browser acceptance runners remain in the showcase and require an unrestricted browser environment.

The authoring environment restored its compatible Elixir/OTP runtime and reused existing exact-version dependency build caches after native Storybook downloads failed through the release proxy. Test/HTTP/package verification used prepared dependency paths and `--no-deps-check`. This does not prove a clean network installation. Normal consumer dependencies in the reusable package use Hex requirements and contain no path/vendor override. The two development hosts retain the original offline source-snapshot overrides for repeatable authoring checks.

Library 0.1.0 remains an unpublished extraction prototype. Clean external install, a supported-version CI matrix, browser acceptance, visual review and a real factory integration are remaining release gates. No independent reviewer or GitHub push is claimed in this batch.
