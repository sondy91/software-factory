# Darkhold review

Reviewed the theme registry, theme hook and workspace integration, original brand SVG and Petal wrappers, login preview state and composition, catalog event routing, and scoped Storybook CSS generation.

## Findings

- Resolved: dedicated login and independent brand controls initially lacked the `.petal-scope` ancestor required by the app's Petal token bridge. The login card and reusable field/loading wrappers now establish that scope, and the button establishes it with a display-contents wrapper. This allows palette colors and the Crimson Iron solid-primary override to reach the actual controls.
- Resolved: final reread found `.login-eyebrow` used decorative `--brand` for small text, producing 4.296:1 contrast in Crimson Iron dark mode. The final source uses readable `--accent` for the eyebrow and footer separator; Node checks now include accent/surface contrast.
- No remaining blocking issue identified in the final reviewed source.

## Verification

- `node scripts/theme-check.cjs` passed: storage denial, invalid preferences, mounting/updating/destroying hooks, simultaneous pickers on one host, and declared palette foreground/background contrast.
- `mix test test/theme_test.exs test/brand_components_test.exs test/login_preview_test.exs test/liveforge_web/darkhold_test.exs` passed on final source: 15 tests, 0 failures.
- Static cascade review: themes are in the final overrides layer; Storybook rewrites its host selectors to `:scope`; its appended light defaults remain in the earlier liveforge layer, so explicit accent palettes take precedence. Primary crimson surfaces use separate primary tokens from readable focus/accent colors.
- Native inputs retain labels and forwarded attributes, help/error descriptions, disabled/readonly behavior, and invalid semantics. Buttons remain native, disable while loading, and expose busy state. Logos avoid internal SVG IDs; meaningful marks have a text name, decorative marks are hidden. Loading text is announced once and reduced-motion rules suppress spinner animation.
- The login composition contains fixed read-only samples outside a form. Client actions send only the preview action and context token. Server routing limits preview handling to the corresponding catalog specimens, and completion messages require both matching context and tick references to avoid stale timer updates after navigation.
- Final source additionally guards SSO-only fixtures against credential actions, announces loading status, resets brand/primary aliases at theme hosts, and removes fixed bronze login styling.
- Integration checks cover all eight palette options across seven application roots, duplicate IDs on login, native controls and forwarded attributes, the actual bounded timer, stale preview contexts, inactive catalog actions, and SSO/disabled guards.
- Login screen Storybook example delegates its preview events. The component-only login-form story is a static specimen; upstream Storybook safely ignores its clicks.

No browser or native UI execution was performed. Visual fidelity, narrow-viewport rendering, and computed browser styles remain outside this source-level review. The test run emitted existing dependency warnings for MDEx and the unavailable EQRCode module.
