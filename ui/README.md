# Liveforge UI monorepo (working name)

The reusable UI package and its consumers live together, with separate Mix projects and dependency boundaries. This is an extraction prototype; no GitHub repository or Hex publication has been created.

| Project | Purpose |
| --- | --- |
| `packages/liveforge_ui` | Public `LiveforgeUI` component APIs, scoped CSS, selected hooks, icons and component registry. No endpoint or demo stores. |
| `apps/showcase` | The existing gallery, PhoenixStorybook, interaction lab and fictional factory compositions, now consuming the package by path dependency. |
| `apps/consumer_smoke` | A minimal independent Phoenix app that imports the same package and serves its assets directly. No showcase dependency. |
| `vendor` | Retained official dependency source snapshots for reproducible authoring checks. Consumers of the package use normal Hex dependencies. |
| `scripts` | Asset builds, package boundary checks and tests of the actual built Hex archive. |

There are still 56 curated primitive APIs, 63 larger showcase patterns and 13 composed examples. Extraction adds a package boundary, not new components or a production-readiness claim. The larger patterns remain showcase code until their application-specific contracts are removed.

## Develop

Requires compatible Elixir 1.18+/OTP, Node 20+ for asset rebuilds and the platform-native Storybook parser/highlighter dependencies. No database is required.

```sh
npm ci
npm run build
cd apps/showcase
mix local.hex --force
mix deps.compile
mix phx.server
```

Open `/foundations`, `/foundations/lab`, `/gallery`, `/storybook`, or the composed screens. The offline `appearance-preview.html` under `apps/showcase` is a snapshot artifact and does not execute LiveView actions.

For the independent consumer, run `mix phx.server` from `apps/consumer_smoke`; it uses port 4100 and serves package assets at `/liveforge-ui/`. The component implementation and built assets are not copied into that application.

## Verify

LiveForge CI runs for changes under `ui/` or to its workflow, independently of the
factory runtime checks. It rebuilds assets with the npm lockfile, runs the Mix
suites against the checked-in dependency snapshots, and tests the unpacked Hex
archive without publishing it. Its Chromium smoke test exercises a LiveView
round trip and the packaged number stepper with keyboard input in the
independent consumer. This is not full browser or accessibility acceptance.

```sh
npm run test:assets
npm run test:showcase
npm run test:library
npm run test:consumer
cd packages/liveforge_ui
mix hex.build
```

From the root, `python scripts/verify-package.py` unpacks the Hex archive, recompiles it as the consumer dependency, tests server rendering and exact asset delivery, then restores the workspace dependency. It is a server/package check, not a browser acceptance test.

`docs/PACKAGING.md` records the boundaries, production integration steps, evidence and limitations. Follow `packages/liveforge_ui/README.md` to consume the library in another Phoenix app. Browser keyboard/focus, screen-reader, responsive visual, upload and reconnect acceptance remain pending.
