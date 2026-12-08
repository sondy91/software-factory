# LiveforgeUI (working name)

A reusable Mix library containing 56 Phoenix LiveView foundation APIs, plus generic branding/loading/theme/icon helpers. Version 0.1.0 is an unpublished extraction prototype. The gallery, Storybook and fictional factory screens are separate applications; they are not dependencies of this package.

## Add the dependency

Inside this monorepo, the showcase uses:

```elixir
{:liveforge_ui, path: "../../packages/liveforge_ui"}
```

An external application can use a pinned Git revision with `subdir: "packages/liveforge_ui"` once this repository is pushed. A future Hex release can use a normal version dependency. No GitHub repository or Hex release has been created by this extraction.

## Render components

In a Phoenix.Component or Phoenix.LiveView module:

```elixir
use LiveforgeUI
```

Use qualified module calls for selective imports. The API names remain those in `registry/components.json`; examples include shared_button, input_field, card, combobox_field, tree_view and number_input.

```heex
<div class="liveforge-ui" data-theme="dark" data-accent="neutral">
  <.card id="settings" title="Execution settings">
    <.input_field id="workspace-name" name="workspace[name]" label="Workspace name" />
    <.number_input id="workers" name="workers" label="Worker limit" min={1} max={8} value={4} />
    <.shared_button type="submit">Save settings</.shared_button>
  </.card>
</div>
```

The consumer owns the form surrounding a submit button, state, validation, uploads, authorization and event handlers. There is no package endpoint, supervisor, database, fixture store or harness client.

## Load the assets

The package includes a prebuilt scoped stylesheet and a self-contained ES module of selected hooks. Consuming these built assets does not require Tailwind or an npm install. To serve them directly, add a static plug before your router in the application's endpoint:

```elixir
plug Plug.Static,
  at: "/liveforge-ui",
  from: :liveforge_ui,
  only: ~w(liveforge_ui.css hooks.mjs)
```

Link `/liveforge-ui/liveforge_ui.css` in the root layout. Import the hook map in your existing browser entry point:

```javascript
import {Hooks} from "/liveforge-ui/hooks.mjs";

const liveSocket = new LiveSocket("/live", Socket, {
  hooks: {...Hooks, ...AppHooks},
  params: {_csrf_token: csrfToken}
});
```

Alternatively, import `deps/liveforge_ui/priv/static/hooks.mjs` and the matching CSS into the host's bundler. Register the hooks once. First-party selectors are scoped to `.liveforge-ui`; global animation/property definitions retain their standard names. Wrap a page, subtree or Storybook canvas in that class and explicitly choose `data-theme="light"` or `"dark"`. Accent keys are neutral, mint, violet, crimson, glacier, emerald, eclipse and silver.

Petal 4.18.0 is pinned to match the bundled browser behavior. Upgrading that dependency requires rebuilding/retesting the assets; do not override it casually. Third-party notices and original icon assets are in `third_party/`. No premium source, React, images or font files are required. The package's compressed assets currently total about 65 KB before HTTP headers; actual transfer depends on server compression/caching.

## Scope and evidence

The public package contains rendering and local interaction primitives. The 63 larger factory/AI patterns and 13 composed screens remain showcase examples, with no package stability promise. They can migrate individually after their domain dependencies are removed. Browser accessibility, focus/keyboard, mobile appearance and reconnect acceptance remain pending. Successful compilation/server tests do not replace those checks.

See the monorepo `docs/PACKAGING.md` for extraction boundaries, verification and remaining release work.
