> Current version 0.4 adds session list and output controls: twelve component stories plus two examples. See EXPLORER.md. The document below records the Storybook adoption in version 0.3.

# PhoenixStorybook and session components — iteration 0.3

PhoenixStorybook 1.5.0 is installed at `/storybook`. Its declared requirements match Phoenix 1.8.16 and LiveView 1.2.13. All ten implemented component functions have native component stories with variations, documented attributes and source previews. Two composed example stories show task/tool layout and a session workspace. The session example owns its event selection state: selecting a timeline entry changes the inspector to the matching fixture payload.

The inventory remains at `/gallery`. Its registry is still the source of truth for grouping, implementation stage, variants and Storybook links. The catalog tracks future work as well as implemented prototypes. `Liveforge.StoryFixtures` derives variation lists from that registry; story files only select their component function. Tests assert story and catalog coverage so the two views do not silently diverge. Neither surface declares production readiness.

## New components

- `session_header/1`: session identity, repository/branch, worker, status, current activity, and caller-owned action slot.
- `execution_timeline/1`: chronological emitted messages/tools/approvals, readable states, empty state, optional event selection with `event-id` payload.
- `event_inspector/1`: selected event input/arguments, output, stderr, duration and exit status; an unselected state. Input and output are escaped, never rendered as raw HTML or executed.

`/gallery/session_workspace` and `/storybook/examples/session_workspace` compose all three. The sample includes a failed regression test so failure inspection is meaningful. These are independent Phoenix implementations of common AI Elements-style patterns. No React or premium AI Canvas source was copied. There is no real agent connection, durable session storage or subprocess stdin channel yet.

Inventory now has 10 component prototypes and 2 composed prototypes; 11 entries remain planned. Session list, richer log controls, intervention and artifact review remain future work. The session composition currently covers header/timeline/inspector, not all planned session capabilities.

## Boundaries and assets

Storybook owns its own LiveSocket. `assets/hooks.js` is shared with the application; `storybook.js` registers those hooks on `window.storybook` without constructing another socket. The catalog's native dialog and log hooks remain available. State-changing component stories are primarily variation specimens: their generic events are logged by Storybook, not wired to an actual agent. Use the catalog for approval/chat/log demonstrations; use the session example for live timeline selection.

Storybook component styles are generated from the existing CSS under native `@scope (.liveforge-story)`. This isolates element selectors from the Storybook shell and maps its light/dark mode classes to the same tokens. Browser support/layout/focus/visual fidelity of this integration has not been verified here. Both light and dark stories need browser testing before release.

The backend is eagerly compiled so invalid stories fail during build/tests. The standalone app is a local prototype. A production host should gate developer tooling according to its authentication and deployment needs.

## Dependencies and license notes

PhoenixStorybook is MIT. It adds Makeup lexers, MDEx and native Markdown/highlighting dependencies on the server. These are not shipped as client application runtime dependencies. Their original licenses/notices are retained, including copyright notices preserved from the package READMEs and full Apache-2.0 text supplied for packages that omit a root LICENSE. The dependency provenance register lists exact versions and source locations.

The package's bundled font CSS refers to Font Awesome Pro/commercial licensing despite a comment describing a free subset. Rather than assume redistribution rights, this distribution removes all font binaries and font CSS, and configures original Unicode/text-symbol fallback icons. The modification is recorded in `vendor/phoenix_storybook/LIVEFORGE-MODIFICATIONS.md`. No Font Awesome font glyphs or premium component source are redistributed. Shell icons are intentionally simpler pending browser QA.

The native libraries were downloaded from official release URLs and passed RustlerPrecompiled checksum validation. Native binaries are excluded from the delivered source archive; normal compilation obtains platform-specific artifacts. The current MDEx version emits Elixir type warnings; tested routes still render. This is documented as dependency follow-up, not suppressed. Full upstream native/transitive licensing and advisory/SBOM review remains a public-release gate.

## Evidence

Fourteen tests pass, including catalog/variant rendering, event correlation, invalid selection handling, Storybook route rendering for every implemented entry, source/reference consistency, and scoped assets/font exclusions. Real HTTP smoke checks and all catalog fixtures are recorded in `evidence/`. The browser suite includes the native Storybook session example, but has not run successfully in this environment. No screenshots or browser interaction verification are claimed.

Sources inspected: official PhoenixStorybook 1.5.0 setup and component-story documentation, its Hex dependency metadata and packaged implementation. Package license text is retained in `vendor/phoenix_storybook/LICENSE.md`.
