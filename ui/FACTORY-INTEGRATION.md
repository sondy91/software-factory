# Use the library in the software factory

The UI workspace is being prepared for import into the factory repository. The factory console does not yet consume the package.

1. Create/push the UI monorepo at the chosen repository location. In this repository the package is located at `ui/packages/liveforge_ui`.
2. In the factory console's `mix.exs`, add `liveforge_ui` as a pinned Git dependency with `subdir: "ui/packages/liveforge_ui"`. Use a local path for local development, and a Hex version after an eventual package publication. Do not depend on `apps/showcase`.
3. Import selected `LiveforgeUI.*` component modules, or add `use LiveforgeUI` to the factory's component/view setup.
4. Serve `/liveforge-ui/liveforge_ui.css` and `/liveforge-ui/hooks.mjs` using `Plug.Static, from: :liveforge_ui`, or bundle the same installed assets through the host pipeline. Merge the exported Hooks into the factory's existing LiveSocket once.
5. Wrap the factory UI subtree in `.liveforge-ui`, with explicit `data-theme` and `data-accent` attributes. Preserve the factory's root layout, route handling and state ownership.
6. Start with a settings form and a task/run detail panel. Connect component assigns/events to real factory data, validation and authorization. Fixture stores and simulated approval/session behavior stay in the showcase.
7. Verify mobile layout, keyboard focus, overlays, streaming updates and reconnect in the actual application. Those browser acceptance checks remain outstanding.

The package is version 0.1.0 and remains an unpublished prototype. Petal 4.18.0 is pinned to match its selected browser bundle. Upgrade CSS, hooks and Elixir APIs together. The separate consumer app demonstrates a dependency-only integration and checks the installed asset bytes, but does not provide a production authentication/storage/harness implementation.
