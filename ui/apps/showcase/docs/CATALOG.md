> Updated in iteration 0.3: PhoenixStorybook is now installed; there are 10 component prototypes, 2 compositions and 11 planned entries. See STORYBOOK.md. The text below describes the earlier catalog iteration.

# Living component catalog

The gallery is now an inventory as well as a playground. `/gallery` lists 23 entries: 21 individual component entries and two composed screens. Seven components and the operations composition have source and prototypes; 15 entries are planned. Nothing is labeled production ready.

Collections: Execution, Developer tools, Interaction, Foundations, Compositions. Search and collection/type/stage filters combine. Filter values and specimen variations live in the URL so a teammate can open the same view. Unknown entries and empty searches have recovery states. The sidebar counts and build-stage totals derive from the same source as the cards.

Select any existing component to inspect a rendered specimen, available states, HEEx usage example, attributes, browser hook, source location, validation status, and next implementation gap. The operations composition includes a three-panel sample and links to the full existing console. The planned session-workspace composition links to the components it will need, so its missing pieces stay visible.

The approval specimen uses local LiveView assigns and never changes the shared operations simulator. Log append events use a bounded stream; the thread composer is local to the specimen. Query navigation resets demo fixtures; examples are deliberately not durable sessions. Planned entries have no fake interactive preview.

## One inventory

`registry/components.json` is the source of truth, loaded at compile time by `Liveforge.Catalog`. It includes title, grouping, type, build stage, preview availability, variants, usage, source, validation and next gap. The JSON also remains readable by coding agents. `@external_resource` makes manifest changes trigger recompilation. Rendering uses a fixed set of HEEx calls; registry text is never evaluated as a template or used to create module atoms.

To add a prototype: implement its function component, add metadata and variants, wire its explicit preview branch in `CatalogLive`, and update meaningful tests. The registry tests ensure an existing prototype has a real source file and every composition reference resolves. To add planned work: add an entry with `stage: planned`, `preview: false`, priority, and clear acceptance gap. Shipping code is not sufficient to mark it ready; browser, accessibility, API and integration checks need evidence.

## PhoenixStorybook

Phoenix has a dedicated `phoenix_storybook` package. Current official documentation describes component variations, groups, attribute/slot documentation, interactive playgrounds and source previews. It supports function components and LiveComponents; this is not React Storybook running HEEx.

This iteration extends the existing small lab without adding another documentation runtime. PhoenixStorybook has **not** been installed. A later adoption should map manifest entries to component stories and variation groups while preserving the inventory's planned-work/readiness metadata. It is worth adopting for a published library when its story authoring, source and docs features reduce maintenance. First verify the exact release against our Phoenix/LiveView versions, hook isolation and desired theme integration. Avoid maintaining independent component inventories in two systems.

Primary sources inspected 14 November 2026:
- https://phoenix-storybook.hexdocs.pm/
- https://phoenix-storybook.hexdocs.pm/components.html
- https://github.com/phenixdigital/phoenix_storybook

## Validation

`mix test`: 10 tests, 0 failures. Server tests cover inventory/source/reference consistency, combined filtering, every entry and variation rendering with unique IDs, unknown/empty results, unsupported variants, escaped query values, local approval isolation, and the existing console/domain checks. Updated browser test code covers catalog filtering, variations, compositions and planned entries but has **not** run successfully in this environment. No new screenshot or browser validation is claimed.

`appearance-preview.html` is an offline HTML snapshot browser for the catalog. It uses Phoenix-rendered fixtures; navigation, filters, variation selection and themes are local preview helpers. It has no LiveView connection, and backend action controls are disabled. Run the actual app to exercise server-backed samples. The server fixtures and source remain authoritative; the offline artifact is for visual review.
