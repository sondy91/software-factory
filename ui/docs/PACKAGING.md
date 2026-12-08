# Consumable package extraction — v0.26

## Dependency direction

Both applications depend on `LiveforgeUI`. The library never depends on either application. Storybook, the gallery, fixture streams, session stores, execution simulation and application routing remain in `apps/showcase`. A second independent Phoenix app compiles and serves components and assets without loading `LiveforgeWeb` or `Liveforge.Application`.

A monorepo is the development arrangement. The consumable unit is `packages/liveforge_ui`, with its own application identity, version 0.1.0, `mix.exs`, license, README, component registry and prebuilt static assets. It has no OTP application callback or supervisor. Host apps own their LiveSocket, endpoint, forms, uploads, server state, subscriptions, data access and authorization.

## Extracted surface

The existing 56 curated primitives now live under the `LiveforgeUI` namespace in 16 library source files, including the public import entry point. Public module/function names are in the registry. Generic logo/loading/theme/icon helpers and field description utilities moved with them. The previous brand fixture generator is now a showcase-only module. Default brand text is generic Workspace; hosts pass their own product name.

All 63 larger patterns and 13 compositions are retained as showcase examples. Their historical contracts may include fixture state and application behavior, so they are not automatically advertised as package exports. They can migrate individually after their inputs/slots/events are made portable. No UI package source references showcase modules, repositories, sessions or harness simulation.

## Assets and ownership

The package ships `priv/static/liveforge_ui.css` and `priv/static/hooks.mjs`. Hosts can serve these through `Plug.Static, from: :liveforge_ui`, or include them in their own build. Prebuilt asset consumers need no Tailwind/npm toolchain. Rebuilding source assets uses the monorepo's existing Tailwind/esbuild tools.

The selected browser behavior is bundled into an importable ES module with no runtime module-resolution dependency. Demo-only ComposerReset and session invalidation overrides stay in the showcase. Package ThemePicker searches for the generic `.liveforge-ui` host. CSS selectors are scoped to that class; global keyframes/custom-property registrations retain their upstream/Tailwind names and should be considered during visual integration. A consumer explicitly chooses light/dark mode and accent attributes.

The current bundle is approximately 81.6 KB JavaScript (20.2 KB gzip) and 481.5 KB CSS (45.4 KB gzip). CSS optimization is future work, not a functional acceptance result. The JS is essentially the selected behavior already used by the prototype. No React or new runtime npm package was introduced.

The Petal dependency is pinned to 4.18.0 to match the bundled browser implementation. Its retained MIT notice ships with the package, alongside Lucide/Heroicons notices and original SVGs. Existing normal dependencies are Phoenix LiveView, Phoenix HTML, Petal and Decimal. Storybook and its optional Markdown/native dependencies are absent from the library's direct dependency list.

## Package integrity

`mix hex.build` produces an actual archive without publishing anything. Its file allowlist includes library code, static assets, the API registry, README and notices. It excludes the showcase, test consumer, vendored dependency snapshots, npm tools, fixture data and application processes. Package metadata intentionally has no repository link until the repository name is chosen and created. Nothing was pushed to software-factory, GitHub or Hex by this extraction.

`scripts/verify-package.py` checks the archive's content allowlist and all 56 source hashes, then makes the separate consumer compile against an unpacked copy outside the monorepo package path. The consumer checks the response body for its own screen and verifies that its CSS and hook responses exactly equal the dependency's installed asset bytes. The consumer cannot load the showcase modules. This guards against hidden source/asset coupling that ordinary path-only tests can miss.

## Integration into the software factory

Once a UI repository exists, pin a Git revision and specify `subdir: "packages/liveforge_ui"` in the factory console dependency. Inside this monorepo, the showcase uses a local path. A future public release can use a Hex version dependency. The package's CSS and hooks must be upgraded together.

The first factory integration should render a small settings/selection/overlay flow using the package and the factory's own data/events. Do not copy the fictional showcase stores into the factory. Verify focus, navigation, reconnect and styling in the actual factory before migrating every screen.

## Verification boundary

Server/package evidence is recorded in VALIDATION.md. Browser acceptance, visual baselines, screen-reader, actual browser file upload/cancel and reconnect checks remain open. The previous prepared browser runner is retained but has not been executed. This is an unpublished extraction prototype, not a package release or an independent browser/accessibility certification.

The authoring environment used existing matching dependency build caches to avoid downloading native Storybook libraries again through a failing release proxy. The public library declares normal Hex requirements; offline path overrides belong only to the two development consumers. Checks using `--no-deps-check` reflect that prepared-cache environment and do not establish a fresh network dependency installation. A clean external install and supported-version CI matrix remain release gates.
