# Petal foundation integration — 0.6.0

Historical integration snapshot. Version 0.8 expands the selected families, hooks and icon subset; see FACTORY.md for the current build and counts.

## Decision and scope

Adopt the free, public `petal_components` 4.18.0 package for shared controls. This version was selected from the official Hex stable-version API. No Petal account, paid product, proprietary source, MCP installation or external service is required. Original agent execution, session, review and approval contracts remain Phoenix-owned.

Working integration:

| Surface | Petal code used | State owner |
|---|---|---|
| Operations console | Run/reset buttons | Existing LiveView + Simulator |
| All chat-thread specimens and console | Conversation, message, scroll behavior, expanding prompt input | Caller LiveView; browser owns the ignored textarea |
| `/gallery/foundation_controls` | Buttons, native select, alert dialog, tool-call panel | Catalog LiveView demo assigns |
| `/storybook/foundations/foundation_controls` | Default and disabled specimens | Storybook event inspection |
| `/storybook/examples/petal_integration` | Interactive profiles, configuration confirmation and chat | Example LiveView |

This adds one catalog entry grouping the foundation controls. Inventory: 17 component prototypes, 2 catalog compositions and 7 planned entries. Storybook has 20 stories/examples, including the additional interactive Petal composition. No item is labeled production-ready.

The configuration dialog confirms a sample profile only. The existing one-shot approval component retains its own server acknowledgement behavior. A visual confirmation widget does not grant authorization to real tools.

## CSS and tokens

Build source now lives under `assets/styles/`; `priv/static/assets/app.css` is generated. Tailwind 4.3.5 compiles Petal's real styles. No Tailwind preflight/reset is imported. Layer order is theme → base → existing Liveforge styles → Petal components → utilities → app overrides. This lets upstream component rules win over broad legacy element styles while retaining deliberate app-level adaptations.

`select_petal_css.cjs` parses the upstream stylesheet with PostCSS and keeps button/spinner/input/select/chat/alert-dialog families, shared selector rules and keyframes. Upstream `vendor/petal_components` is unchanged. The generated subset is marked as a derivative. Adding another Petal family requires extending this allowlist and reviewing its hook/icon requirements; installing the package alone does not enable the entire library in our showcase.

`petal.css` bridges Petal's primary ramp and foreground tokens to `--accent` / `--accent-ink`. Neutral is still the default, with white primary controls on dark surfaces and black primary controls on light surfaces. Optional mint/violet themes continue to work. Native select arrows keep right padding and a contiguous focus outline. The entire chat composer has one border and focus ring; the textarea has no separate ring. Mobile textarea text is 16px to avoid focus zoom.

Native Storybook scopes the compiled stylesheet to `.liveforge-story`; CSS property registrations stay at the top level. Light/dark Storybook behavior still needs browser review.

## Browser boundary

The build imports only `PetalChatComposer`, `PetalChatScroll` and `PetalAlertDialog` from the upstream module and tree-shakes unused exports with esbuild. The upstream module also installs its small global accordion event helper; that bootstrap side effect is retained. Hooks merge with our existing ones in both LiveSockets; the Storybook adapter does not construct another LiveSocket.

The composer adapter adds a 500-character client limit and guards IME composition Enter events. The server trims/bounds messages and retains at most 20. An accepted submission sends `pc-chat-set-input` to the specific `_composer` ID, clearing only that textarea after acknowledgement. Unknown IDs cannot produce an arbitrary selector. Message text remains HEEx-escaped. No raw HTML token-streaming path is enabled, and no model API is called. Chat history still resets on LiveView remount; persistence is future work.

Two original Heroicons 2.2.0 SVGs are included as CSS masks for Petal's arrow/close icon names, with the MIT notice. The earlier Lucide subset remains available to our components. No icon or React runtime is installed.

## Dependencies and build

New server dependencies: Petal Components 4.18.0, Phoenix HTML Helpers 1.0.1, Phoenix Ecto 4.7.0, Ecto 3.14.3 and Decimal 3.2.0. Petal uses Ecto for form support and UUIDs; no database, Ecto SQL, Postgres driver or repository is configured. Existing Phoenix/LiveView and Markdown/highlighter versions remain pinned through path overrides. This vendored arrangement continues the prototype's existing distribution approach.

Build-only npm packages are pinned and locked: Tailwind CSS/CLI 4.3.5, esbuild 0.28.2 and PostCSS 8.5.33. Playwright remains development-only. See `build-tool-dependencies.json` and retained notices in `build-tool-licenses/`. Native Node modules and `node_modules` are not shipped in the archive.

```sh
npm ci
sh scripts/build-assets.sh
mix test
mix phx.server
```

The application ships prebuilt assets. See `evidence/asset-sizes.json` for exact raw/gzip sizes. The CSS subset materially reduces the full upstream build, but CSS is still larger than the original custom-only prototype. This is a trade-off for reusing a maintained foundation. No browser performance benchmark has been run.

## Verification and remaining limits

30 server tests pass, including foundation routes, all component variations, all 20 Storybook stories/examples, profile allowlisting, escaped chat content and targeted composer acknowledgement. All 93 catalog/console/session snapshots are regenerated. HTTP smoke checks exercise the console, catalog, Storybook and delivered assets. Both stylesheets parse and contain no unresolved Tailwind `@apply` directives. JavaScript syntax checks pass.

The browser suite now covers profile changes, native alert-dialog interaction, Enter versus Shift+Enter, composer clearing, neutral theme/focus styling and screenshots. It has not run successfully here: the previously observed Chromium Unix-socket restriction remains an environment limitation. Browser focus behavior, textarea growth, mobile layout, Storybook CSS scope, reduced motion and reconnect behavior are pending verification. No screenshots or visual-regression results are claimed.

Upstream optional QR encoding emits an `EQRCode.encode/2` warning because that optional package is absent. QR components are not part of this integration. The pre-existing MDEx type warning also remains. These are documented rather than suppressed.

## Licensing

Petal, Phoenix HTML Helpers, Phoenix Ecto and Heroicons are MIT. Ecto and Decimal are Apache-2.0. Original files/notices are retained; Ecto's official Hex archive omits a root license file, so README copyright information plus the full Apache-2.0 text are provided in `vendor/ecto/LICENSE-NOTICE.txt`. No Ecto logos are copied. The upstream Petal source remains unchanged; our CSS subset and hook adapter are documented adaptations. See `LICENSE-AUDIT.md` and the dependency registers.

Primary sources:

- https://hex.pm/packages/petal_components
- https://github.com/petalframework/petal_components
- https://petal.build/components/install
- https://petal.build/components/chat
- https://petal.build/components/theming
- https://petal.build/pricing
