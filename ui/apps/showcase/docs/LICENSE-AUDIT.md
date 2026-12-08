# License and provenance register

Prototype component audit (14 November 2026):

| Item | Source used | Disposition |
|---|---|---|
| Agent card | Original HEEx/CSS and fictional run data | MIT project code; no AI Canvas source copied |
| Plan/progress | Original ordered-list markup and progress logic | MIT; premium AI Canvas plan runner excluded |
| Tool panel | Original details/summary and escaped text | MIT; no React tool implementation copied |
| Approval | Native browser dialog API + original hook | MIT; general documented browser pattern, no Petal/Doggo source copied |
| Log viewer | Phoenix streams API + original plain-text rendering | MIT project code; Phoenix dependencies retain their licenses |
| Chat thread | Original HEEx form/message composition | MIT; no model SDK bundled |
| Activity orbit | Original CSS borders and rotation | MIT; no premium design-system source/assets |
| Icons | Two pinned Lucide SVGs plus existing Unicode symbols | SVG subset retains ISC and Feather-derived MIT notices in `third_party/lucide/LICENSE`; no icon runtime |
| Typography | System UI/monospace stacks | No font files redistributed |
| Images | None | No media asset license required |

The source research snapshots are separate from implementation. The archive includes inspected root license notices beside these snapshots. The MIT requirement to retain copyright/license notices applies when copying substantial source even where marketing FAQ wording says credit is unnecessary. Do not transfer the free repository license to separately proprietary items.

Candidate sources: AI Canvas free, shadcn/ui, Petal Components, SaladUI, Doggo, Basecoat, Web Awesome public core, HyperUI, daisyUI core, PrimerLive and Floating UI have inspected MIT root notices. Mishka has an inspected Apache-2.0 notice (retain notices and identify modifications); Lit has BSD-3-Clause (retain notice and non-endorsement requirements). Fluxon and Petal Pro require commercial terms; their application licenses do not establish component-library redistribution rights. Web Awesome Pro assets are excluded. Preline current LICENSE contains additional Fair Use/noncompeting-product restrictions; exclude unless clarified in writing. No source from these candidate libraries was copied into original prototype components.

## Runtime dependencies

The `vendor/` tree contains official Hex source archives to make this environment's registry failure reproducible. Every dependency retains its original files and license. `mix.exs` uses explicit path overrides. Source packages are not newly licensed by this project's MIT file. Phoenix and LiveView browser distributions are copied byte-for-byte from matching vendored packages; corresponding license texts are also copied into `priv/static/assets/licenses/`.

The dependency register records the selected package versions, official archive URLs, local source-tree hashes and shipped license files. `dependency-provenance.json` and `dependency-license-files.json` describe the final source snapshot. No claim is made that every package is the newest available dependency or that a complete vulnerability scan ran. Phoenix 1.8.16 / LiveView 1.2.13 were verified against official Hex API stable-version fields.

The development-only browser test tool is Playwright, Apache-2.0; it is not bundled in the runtime JS. The browser itself has separate distribution terms and is installed by Playwright on the developer's machine. No browser binary is redistributed here.


## Storybook and explorer additions

New session header/timeline/inspector/list/output code is original MIT implementation of common interface patterns. PhoenixStorybook is MIT; Makeup/EEx lexers use BSD-2-Clause or MIT as recorded, Nimble and RustlerPrecompiled use Apache-2.0, MDEx/native/highlighting libraries use MIT. Original copyright and license notices are retained. Native binaries are excluded from the distributable source ZIP. Bundled Font Awesome font artifacts with commercial headers were removed; original text-symbol CSS is used instead. Full dependency/native-transitive audit remains a public-release gate. See STORYBOOK.md and dependency-license-files.json for exact versions and modifications.


## Source review and trace additions

Code blocks, traces, file navigation and diffs are original MIT HEEx/CSS/hook code inspired by documented common patterns. Existing Makeup Elixir lexing is reused with its retained dependency notices. Token text is rendered through HEEx rather than raw HTML. No React/premium component source, new dependency or additional creative asset was copied.


## Control polish 0.5.1

The chat send arrow and native-select chevron use Lucide SVG geometry pinned to commit `55782beff3a0133df79c417eb68f96e8f19e2404`. Original SVGs, full upstream ISC/MIT notices and source reference are retained in `third_party/lucide/`. Both icons appear in the upstream Feather-derived list, so the MIT notice is included alongside ISC. The arrow is adapted to a server-rendered HEEx icon function; the chevron is embedded as a CSS data URI with a neutral stroke. No `lucide-react`, React, Radix or icon JavaScript package is installed.


## Petal integration 0.6

Only the public MIT `petal_components` 4.18.0 package is used. No Petal Pro source or account-gated example was copied. New server dependencies and notices are recorded in the provenance register. Phoenix HTML Helpers/Phoenix Ecto are MIT; Ecto/Decimal are Apache-2.0. Two Heroicons 2.2.0 SVGs are MIT, retained in `third_party/heroicons/`. Generated CSS and offline HTML retain relevant notices. Build-tool licenses and exact versions are captured separately. Petal source is unmodified; our selected CSS derivative and composer hook adapter are identified in PETAL.md.


## Session controls 0.7

New session-control rendering, simulator, store and hook adapters are original MIT project code composed from the existing public MIT Petal dependency. No new third-party package, icon, image, font or proprietary source is added. Existing notices remain in the archive and offline preview.


## Factory batch 0.8

No new dependency versions, paid source, images or fonts were introduced. Public MIT Petal command/combobox/progress/toast primitives and source were reused with retained notices. Additional original Heroicons 2.2.0 SVGs are recorded under third_party/heroicons with the existing full MIT notice. Monitoring SVG/chart code and app adapters are original project MIT code. No ECharts or chart package was copied or loaded.


## Delivery workflow update 0.9

Task queue/run history reuse the already-vendored public Petal MIT buttons. Artifact preview and verification aggregation are original MIT HEEx/Elixir/CSS. No dependency, icon, font, image, or premium-source addition in this batch. Existing notices remain applicable.


## AI pattern update 0.10

Eight new components are independent MIT Phoenix implementations inspired by public shadcn patterns and the free AI Canvas Glass AI Composer. No upstream React implementation, premium source, AI Canvas icon, image, font or background was copied. AI Canvas free component code and its separate icon-license terms must not be conflated. Existing public Petal buttons and MIT Heroicons are reused; package versions and notices are unchanged.


## Factory controls update 0.11

The public MIT Petal data table/state/list engine and pagination/skeleton CSS are now selected. Heroicons v2.2.0 optimized/24/solid chevron-left and chevron-right SVGs are preserved with source references and the existing MIT notice. Questionnaire, native sidebar and response code are original MIT. No new runtime package or premium source was introduced.


## Interaction foundations update 0.12

ContextMenu, Popover positioning and Resizable reuse the existing public MIT Petal Components 4.18.0 source; its original LICENSE.md remains in vendor and the offline notice template. Selected CSS is a generated derivative, not a vendor source edit. Host components, tokens, adapters and fixtures are original project MIT. No npm/Hex package, font, image, icon asset, account-gated Petal example, React implementation or AI Canvas premium source was added. Source-level license reuse is clear for this batch; full transitive/SBOM/advisory review remains an open-source release gate.


## Session observation update 0.13

Session event normalization, fixture adapter, conversation, composition and styles are original project MIT. Existing Petal resize and previously integrated components are reused with retained MIT notices. No npm/Hex dependency, creative asset, icon, font, proprietary source or account-gated example was added. Existing dependency notices and release audit obligations remain.


## Message actions update 0.14

Message normalization, action rendering, clipboard hook, local follow-up owner and styles are original project MIT. The existing free Petal prompt/button primitives and retained notices continue to apply. No runtime package, icon/font/image asset, account-gated example, proprietary AI Canvas source or React implementation was added.


## Rich response update 0.15

Existing MDEx/MDEx Native package notices are MIT. The exact locked Comrak 0.59.0 crate was SHA-256 checked against Cargo.lock; its Cargo manifest declares BSD-2-Clause and its COPYING notice is preserved in third_party/comrak with provenance, and in the offline notice template. This clarifies that native Rust transitives are not all covered by the binding package MIT notice. No Comrak source/native binary, new runtime package, proprietary source, icon/font/image asset or React implementation was added. Full native/transitive SBOM/advisory review remains pending.


## Darkhold entry update 0.16

New palettes, CSS, original monogram/sigil, fortress motif and preview state are original project MIT. Existing public MIT Petal input/button/loading primitives are reused unchanged with retained notices. Supplied mockup images/character artwork were used as visual direction and are not embedded or redistributed. No font/image/icon asset, new runtime dependency, paid component or proprietary source was introduced.

## v0.21 display primitives

Badge, skeleton and pagination reuse public Petal Components 4.18.0 under its retained MIT notice (vendor/petal_components/LICENSE.md). Avatar/progress/separator/empty-state wrappers, the avatar visibility hook and priv/static/images/avatar-geometric.svg are original Liveforge MIT project code/artwork. No portraits, downloaded fonts, commercial component source or new runtime dependencies were added. The offline preview retains the existing third-party notices and embeds the original SVG fixture.

## v0.22 structure primitives

StructureComponents and the sheet CSS are original MIT project code. The segmented single-choice wrapper reuses our existing radio-group API; sheets reuse our dialog wrapper and the retained public MIT Petal AlertDialog hook. No premium AI Canvas/shadcn source, new font/image/icon asset, JavaScript runtime dependency or commercial component package was introduced. The existing Petal notices remain included.

## v0.23 composed controls

The alert-dialog wrapper reuses public Petal Components 4.18.0 and its retained MIT notice. Button/input groups reuse existing Liveforge primitives; slider markup, range feedback hook and field-attribute helper are original project code under the project MIT license. No premium source, new font/image/icon asset or npm runtime dependency was introduced. The existing Heroicons and Petal notices still apply to the destructive confirmation glyph and dialog source.

## v0.24 choice extensions

Multiple selection, chips and remote option rendering reuse the existing public MIT Petal source and notices. The local request-lifetime adapter, choice fixtures, audit and example wrappers are original project code under the project MIT license. No new package, icon, font, image or commercial source was introduced. Upstream source remains unchanged.

## Foundation gap closure v0.25

UtilityPrimitives and FormPrimitives are original MIT HEEx/CSS/hooks using native browser/Phoenix APIs and wrappers around existing vendored public MIT Petal ContextMenu, Resizable, Toast, Command, Tree and Chat. No PhiaUI, Doggo, shadcn, AI Canvas premium or commercial Petal source was copied. No new runtime npm or Hex package is introduced. The icon subset adds eight original optimized Heroicons SVGs from the existing pinned v2.2.0 tag for tree/reveal/clipboard/upload use; original files and SHA-256 provenance are in third_party/heroicons, with the retained MIT notice. The generic API includes 25 supported names across retained Heroicons/Lucide assets; their original notices remain applicable. Existing system fonts are unchanged.
