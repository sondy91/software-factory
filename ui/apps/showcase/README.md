# Showcase consumer (v0.26)

This application now depends on `../../packages/liveforge_ui`. Run asset builds from the monorepo root. The gallery, Storybook and offline preview render the same library APIs used by external consumers. Demo state and larger fictional factory patterns remain here. See `../../README.md` and `../../docs/PACKAGING.md` for the canonical setup.

---

# Liveforge — Phoenix AI operations component experiment

An isolated Phoenix 1.8.16 / LiveView 1.2.13 component prototype. Version 0.25 contains **56 curated primitives**, 63 larger component patterns and 13 compositions: **132 catalog entries** and **134 PhoenixStorybook leaves**. Open `/foundations`, `/foundations/lab`, `/gallery`, `/storybook`, or the composed factory screens. The baseline includes forms, choices, overlays, layout, display utilities, code/trace/chat parts and real LiveView upload rendering.

See `docs/FOUNDATION-COMPLETION.md` for the new generic APIs and remaining gaps, `docs/FOUNDATION-AUDIT.md` for the generated inventory, `docs/VALIDATION.md` for verification limits, and `docs/LICENSE-AUDIT.md` for source rights. Browser/visual/accessibility/reconnect acceptance is still pending; implemented entries remain prototypes.

## Run

Requires Elixir 1.18+ and compatible Erlang/OTP (tested compilation with OTP 27).

```sh
mix local.hex --force
mix deps.compile
npm ci
sh scripts/build-assets.sh
mix phx.server
```

Open `http://localhost:4000/foundations/lab`, `/gallery`, `/storybook`, `/sessions`, `/factory`, or `/workbench`. No database is required. Node 20+ is needed only to rebuild the CSS and selected Petal hooks; prebuilt assets are included. Storybook’s Markdown/highlighting dependencies download checksum-verified platform-native libraries during compilation; network access to their official releases is required. Native binaries are not included in this source archive. Dependencies are shipped as official Hex source snapshots in `vendor/` because the authoring environment could download packages but its Hex registry connection failed. Path overrides are deliberate; original notices are retained. This is a reproducible prototype distribution choice, not the recommended long-term package manager workflow. See `docs/LICENSE-AUDIT.md` and the dependency provenance register.

Use Run simulation to emit PubSub progress/log events. Pause/Reset replay the fixture. Review request opens a native dialog; approve/deny changes a shared server decision but executes no external action. Send messages to add operator context. The default palette is neutral black/white; mint and violet are optional. Button labels use 14px text, selects reserve arrow padding, and the chat composer has one continuous border and shared focus ring. The original Lucide SVG subset remains available. Petal controls use a small MIT Heroicons subset as CSS masks, without an icon JavaScript runtime. Theme/accent preferences are browser-local. See `docs/UI-POLISH.md` and `docs/PETAL.md`. The catalog exposes individual component variations, contracts, planned work and composed examples. The fixture tool panel's “12 tests passed” is sample content, distinct from this app's actual server test suite.

## Validate

```sh
mix test
npm install
npx playwright install chromium
# In a second terminal, with mix phx.server running:
npm run test:browser
```

Browser testing has not succeeded in the constrained authoring environment. Read `docs/VALIDATION.md` before treating any behavior as verified. The test script generates screenshots in `evidence/` and checks desktop/mobile/themes/focus/reconnect/reduced motion. Add reviewed visual baselines and accessibility audit before release.

The generated `appearance-preview.html` (not committed because of its size) can be opened directly for a labeled offline appearance preview. It includes local catalog navigation, search/filter controls, variation snapshots and theme/accent controls; backend actions are disabled.

## Deliverables

- `docs/RESEARCH.md`: ecosystem and architecture comparison, primary sources and scope limitations.
- `docs/OPPORTUNITIES.md`: prioritized components, existing Phoenix equivalents, complexity and licenses.
- `docs/ARCHITECTURE.md`: rendering, tokens, JavaScript ownership, APIs, package layout and agent metadata.
- `docs/LICENSE-AUDIT.md`: component-level provenance and reuse/exclusion decisions.
- `docs/VALIDATION.md`: actual evidence and unverified work.
- `docs/ROADMAP.md`: foundation selection, production contracts and release gates.
- `registry/components.json`: initial agent-readable component metadata.
- `research/`: inspected source excerpts, licenses and repository maintenance observations.

This app has no production authentication and uses a fixed prototype secret. Treat it as a local demonstration. Preserve `vendor/` and browser asset notices in redistributions. The original project files are MIT; third-party packages retain their own licenses.

Session controls in `/sessions/:id` now simulate cancel/retry, bounded operator instructions and one-shot scoped permission decisions. They synchronize through PubSub and recover from a node-local snapshot after remount. Existing process output and traces remain labeled attempt-1 fixtures; no real harness executes. Try `/storybook/examples/session_interventions` for an isolated interactive example.

Version 0.8 adds subagent activity, context/token metrics, command palette, model/settings inputs, notifications/toasts and SVG monitoring, composed at `/factory`. This batch used GPT-6.1 Terra for component implementation and GPT-6.1 Sol for an independent source review. The data and settings are sample-only; browser validation is pending.

Version 0.9 adds task queues, run history, generated-artifact inspection and verification checks. At `/factory`, selecting a task scopes its attempts; selecting an attempt scopes checks and artifacts. Terra implemented the component families and Sol reviewed the implementation. All data remains fictional; see `docs/WORKFLOW.md`.

Version 0.10 adds eight AI patterns: test results, stack trace, sources, inline citation, checkpoint, prompt suggestions, prompt input and sample attachment chips. Open `/workbench` for the composed review/continue flow. Historical v0.10 validation: 103 server tests passed; browser access remains blocked here. The reference-coverage matrix distinguishes implemented prototypes, partial patterns, planned work and excluded premium source.

Version 0.11 implements the questionnaire, sortable/paginated Petal data table, native responsive sidebar, and a bounded response simulator with latest-snapshot recovery. Current validation is 126 passing server tests and 25 passing HTTP checks; browser QA remains unverified. The response demo is shared and node-local, with no real provider or durable storage.

Version 0.12 adds public Petal context menus, named native popovers and keyboard/pointer resizable workspaces to the gallery, Storybook and workbench. Terra implemented; Sol reviewed and re-reviewed stale context and pointer cleanup fixes. Current evidence: 140 passing server tests, 15 new HTTP checks and passing Node adapter checks. Browser behavior remains unverified. The next priorities are browser validation, real session logs/traces/chat integration, and durable authenticated approvals. See `docs/INTERACTIONS.md`.

Version 0.13 adds the session conversation component and `/sessions/:id/observe`: shared session/run/attempt event projections, correlated payload/output selection, resizable panes and local fixture replay. The adapter boundary currently accepts four known demo sessions; no real harness is connected. Terra implemented and Sol reviewed. Current validation: 155 passing server tests and 15 new passing HTTP checks. Browser verification remains pending.

Version 0.14 adds message copy/inspection and source-bound local follow-up drafts. Existing drafts require explicit replacement; stale confirmations/forms are rejected. Source-scoped receipts remain local and no instruction is sent. Terra implemented the component/hook, root integrated draft state, and Sol reviewed. Current evidence: 169 passing server tests and 15 new passing HTTP checks; browser clipboard/accessibility behavior is unverified.

Version 0.15 adds bounded safe Markdown responses using the existing parser, formatted streaming previews, literal source disclosure and incomplete-code/clipboard fixes. Terra implemented; Sol reviewed and re-reviewed. Current evidence: 180 passing server tests and 15 new passing HTTP checks. Browser behavior remains unverified; no provider/harness is connected.

Version 0.16 adds eight palette choices, configurable logo variants, shared form/button/loading specimens and a responsive login preview at `/login`. The preview has read-only samples and sends no credentials; authentication and SSO are not wired. Current evidence: 195 passing server tests and 27 new HTTP checks. Terra implemented; Sol reviewed and re-reviewed. Browser appearance and accessibility remain unverified.

Version 0.16.1 adds a 16px leading inset to code lines and 12px/14px textarea padding. Brand and login components use generic defaults and accept caller-provided product names; loading defaults to `Loading…`. See `docs/UI-REFINEMENTS.md`.

Version 0.17 adds factory directories for `/factory/runs`, `/factory/tasks`, `/factory/agents`, and `/factory/settings`. The catalog adds 10 reusable components and four compositions. See `docs/DIRECTORIES.md` for the URL state and fixtures.

Version 0.18 adds Pull Requests, task intake, the operator inbox, and worker management. See `docs/DELIVERY-UI.md` for the preview workflows and their connection points to a factory backend.

Version 0.19 extracts eight UI foundations with individual specimens and a playground at /foundations. Existing forms now reuse shared field rendering. The primitive inventory and remaining batches are tracked in registry/foundations.json; see docs/FOUNDATIONS.md.

Version 0.20 adds seven reusable interactive foundations: combobox, dialog, dropdown menu, popover, tooltip, tabs and accordion. The dedicated playground now has 15 primitives; catalog totals are 78 component entries plus 13 compositions. See docs/FOUNDATIONS.md for contracts, reuse, browser boundaries and remaining work. Server tests and hook unit checks pass; browser acceptance is pending.

Version 0.21 adds badge, avatar, separator, progress, skeleton, empty state and pagination. /foundations now showcases 22 primitives, with 98 total catalog entries and 100 Storybook leaves. Existing status labels, agent cards and empty session lists reuse the generic APIs. The avatar supports image loading/error fallbacks; pagination supports native URLs or caller events. See docs/FOUNDATIONS.md for API and validation details.

Version 0.22 adds alert, breadcrumb, toggle group, field group, scroll area, semantic table and sheet. /foundations now contains 29 primitives, with 105 catalog entries and 107 Storybook leaves. Execution settings, the factory directory shell and task queues reuse these APIs. 260 server tests and 43 HTTP rendering checks pass; real-browser acceptance remains pending. The batch adds no JavaScript runtime dependency.

Version 0.23 adds alert dialog, button group, input group and slider, bringing /foundations to 33 primitives (109 catalog entries; 111 Storybook leaves). Existing profile confirmation and execution settings actions reuse the generic APIs. Shared field-attribute wiring is extracted, and the native slider has immediate local feedback. 273 server tests pass. Browser acceptance remains pending; scripts/foundations23-browser.cjs is prepared but unexecuted.

Version 0.24 extends the shared combobox with multiple selection, a selection cap, asynchronous LiveView search and recoverable loading/error handling. /foundations includes a Choice capabilities section; the curated count remains 33. The local API/specimen audit is in docs/FOUNDATION-AUDIT.md and registry/foundation-audit.json. 283 server tests and 11 HTTP checks pass. Browser tests are prepared but unexecuted; the remote demo searches a local fixture. See docs/FOUNDATIONS.md for caller contracts and limits.
