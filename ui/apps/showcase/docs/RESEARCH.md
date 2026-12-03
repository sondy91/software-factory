# Phoenix AI component ecosystem: research and recommendation

Research date: 14 November 2026. Prototype name: **Liveforge** (working label, no naming clearance). Scope: public documentation, repository metadata and licenses, selected dialog/select implementations, one live reference dialog interaction, and the included proof of concept. This is an engineering assessment, not an accessibility certification or a legal opinion. Source repositories and source files were inspected; not every library received browser testing. Do not interpret a feature claim as independently verified behavior.

## Recommendation

Build an **AI operations extension for Phoenix**, with HEEx rendering and a portable token/CSS layer. Reuse one established Phoenix foundation for general controls after a focused integration spike. Petal is the first candidate, Doggo the alternative when control over styling and semantics is paramount; Salad is a useful comparison. Adopt Basecoat selectively for generic HTML consumers, rather than running its auto-initializers and a Phoenix control system over the same elements. Do not launch a broad general-purpose component library before validating demand for the agent components.

This recommendation changes the original premise: Petal's current homepage advertises 213 MIT components, a playground, MCP, and a design skill. Agent installation and cohesive tokens are already being addressed. Differentiation should be execution state machines, permissions, bounded live output, reconnect recovery, and composable run/workspace interfaces.

The prototype independently implements seven domain components and a small CSS system to test that boundary without committing the whole library to a vendor. It deliberately uses built-in dialog, progress, details, input and select behavior. This is a focused feasibility experiment; general menu/combobox behavior should come from the selected foundation.

## Ecosystem comparison

Polish below is an assessment of the documented design language and inspected examples, not a scored usability study. Maintenance dates are repository **push dates**, which may include non-release work. Full machine-readable observations and downloaded licenses are in `research/` in the delivery archive.

| Library | Design / scope / themes | Runtime and behavior | DX, maturity, maintenance | License and Phoenix fit / gap |
|---|---|---|---|---|
| AI Canvas | Expressive animated React components, blocks, agent interfaces, design systems; free Andromeda Legacy and proprietary Andromeda Pro | React, TypeScript, Tailwind; animation dependencies vary by item. Server state is not portable React state | shadcn registry, prompts, MCP; repo pushed Nov 12 | Public repo MIT does not authorize premium items. Plan runner is explicitly Premium. Independently implement interaction patterns; audit every free registry item and asset before copying |
| shadcn/ui + AI Elements | Restrained SaaS styling, CSS token themes; plan, tool, terminal, queue, context, subagent, file tree and confirmation patterns | React primitives and component-specific dependencies. Current Basecoat docs compare against shadcn's Base UI implementation; older recipes may use Radix. Never assume a single primitive backend across versions | Editable source/registry and agent tools; repo pushed Nov 13. Excellent composition reference | MIT repository. Reuse permitted source with notices; React composition, portals and hooks require redesign. Most valuable contribution is contract and state vocabulary |
| Petal Components | Broad cohesive Phoenix system; forms, overlays, navigation and application patterns; token customization | Native HEEx plus JS behavior. Inspected current alert dialog uses native dialog and a hook, with cancel focus and Escape handling | Current website advertises 4.17, 213 components, playground/MCP/design skill. Repo pushed Nov 11 | MIT components; Petal Pro separately commercial. Best first foundation spike. Avoid reproducing its standard controls; extend AI workflows |
| SaladUI | shadcn-like Phoenix components and storybook; charts, command, forms, overlays | Native components + own browser state machines. Inspected dialog imports FocusTrap and ClickOutsideMonitor; config maps Escape, state, visibility and ARIA | Storybook displayed 1.3.0; repo pushed Aug 11. Good source-level customization; validate hook cleanup during patches | MIT. Good visual match, but adopting its behavioral runtime is a real dependency, not CSS alone |
| Fluxon UI | Polished cohesive Phoenix forms, overlays, tables, calendars, themes | LiveView/Tailwind, public modal API supports JS commands and server opening; implementation is private | Current homepage announces v3. Private Hex installation requires license key; no public push date asserted | Commercial; app use and redistribution are different rights. Exclude source from open-source package. Evaluate as a paid app foundation only |
| Doggo | Headless semantics and accessibility; style entirely controlled by consumer | Hex components + npm hooks. Current dialog uses native browser features with fallbacks and explicit handling of DOM moves | Docs v0.18.4; diagnostics detect missing accessible names. Repo pushed Nov 2 | MIT. Strong primitives candidate, more visual work than Petal. Important evidence that LiveView DOM moves require dialog-specific care |
| Mishka Chelekom | Broad generated HEEx templates, variants, UI kit | Phoenix templates/generation; selected components carry their own JS requirements | Generator approach and Igniter ecosystem; repo pushed Nov 14 | Apache-2.0. Preserve license/notices and identify modifications when adapting. Interesting installation model; generated upgrades need reconciliation |
| Basecoat | shadcn-like generic HTML; semantic classes, multiple current style packs | Tailwind build CSS + optional vanilla controllers. Dialog is native; custom select maintains a WeakMap of state, hidden input and ARIA active descendant | Current docs v1.1.0; Jinja/Nunjucks macros; repo pushed Oct 23 | MIT. Strong generic HTML styling candidate. Initialization/update lifecycle must be wrapped for LiveView; an automatic observer alone does not establish correct ownership |
| Web Awesome | Full web component suite, CSS tokens/themes, forms, overlays, browser-focused interactions | Custom elements with shadow DOM and component runtime; opt-in imports. SSR documentation exists, but that does not establish native Elixir SSR support | Built-in accessibility/browser/visual-test docs; successor path from Shoelace; repo pushed Nov 13 | Public core MIT; Pro patterns/assets separate. Best cross-backend primitive contender; test property/attribute sync, composed events and form association |
| Preline | Very broad Tailwind blocks/plugins with polished admin patterns | Tailwind + imperative JS plugins; third-party integrations may add dependencies | Homepage advertises v5.1; repo pushed Nov 11; dynamic insertion needs reinitialization and cleanup | **Not a clean MIT assumption**: current LICENSE includes MIT plus Fair Use restrictions on competing products and additional redistribution terms. Exclude from this distributable foundation pending written clarification |
| HyperUI | Many attractive HTML/Tailwind snippets for marketing and apps | Mostly markup; an appearance snippet is not a complete accessible dropdown controller | Copy/paste DX, repo pushed Nov 12 | MIT. Useful layouts, limited behavioral foundation; inspect each snippet and associated assets |
| daisyUI | Semantic CSS classes and many theme palettes; broad form/app coverage | Tailwind CSS plugin; behavior often uses native HTML or consumer JS | Current homepage 5.8.0, agent/MCP docs; repo pushed Nov 14 | MIT core; premium templates separate. Fastest low-runtime styling baseline. Palette discipline needed to keep professional visual consistency |
| PrimerLive | GitHub-like developer interface patterns | Phoenix implementation of Primer; dependent assets need their own audit | Repo pushed Oct 17; development branch is default | MIT repository. Good developer-tool semantics; strong existing visual identity, less appropriate for a distinct AI product brand |
| Lit | Portable custom element implementation toolkit, not a designed library | Reactive templates, shadow DOM, scoped styling and slots | Well-established standards-oriented ecosystem; repo pushed Nov 5 | BSD-3-Clause; preserve notice and non-endorsement condition. Useful for isolated rich islands, unnecessary for basic HEEx cards |
| Floating UI | Positioning engine, no visual design | DOM package can position menus/tooltips without React; consumer supplies interactions | Active repo Nov 12 | MIT. Reuse for placement when a chosen primitive needs it; does not itself implement menu keyboard semantics |

## What implementation inspection established

* Basecoat's documented dialog uses `showModal()` and native modality; in the live demo, opening focused the Name input and Escape returned focus to the trigger. This was actually exercised in the cloud browser.
* Petal's current alert dialog explicitly composes native dialog and a small hook. This supports a hybrid recommendation independently of bundle-size intuition.
* Doggo's dialog controller includes feature tests and handling of a dialog moved during DOM updates. A native element does not eliminate LiveView integration work.
* Salad's dialog defines browser-side open/closed transitions, ARIA and keyboard configuration, and a focus controller. Translating just its markup would discard material behavior.
* Basecoat's select writes selected values into a hidden input, maintains active options, and synchronizes ARIA. Any Phoenix wrapper must emit appropriate input/change events and keep server updates in sync.
* AI Elements' public index provides directly relevant domain patterns. Internal React runtime code should not be preserved merely to match the API surface.

Source snapshots are for research provenance only, not dependencies used by the prototype. Premium source is excluded. No reference screenshot is redistributed. The orbit motif is an independent CSS implementation of a common animated activity concept.

## Four architecture strategies

Relative resource and bundle comparisons are expectations, not measurements. The prototype's actual bytes are reported separately.

| Criterion | A: Phoenix native | B: generic HTML/CSS + controllers | C: Web Components | D: hybrid (recommended) |
|---|---|---|---|---|
| Complexity | Simple rendering; custom rich behavior costly | Two wrapper layers; explicit lifecycle adapter | Event/property/SSR bridge; shadow styling | Moderate, provided each DOM subtree has one owner |
| Accessibility | Semantic HTML strong; composites still need behavior | Depends on chosen controllers and markup contract | Reuse mature primitives; test composed focus/forms | Native elements + audited primitives; shared test suite |
| Fidelity/motion | CSS/JS commands strong for common transitions | CSS/WAAPI portable and precise | Rich internal transitions; token/part limits | CSS first, isolated animation or editor engine as needed |
| Browser size/CPU | LiveView client baseline, small hooks | CSS plus selected controllers | Runtime plus selected element modules | Baseline plus feature-level imports; measure per route |
| Server resource | Per-connection process/assigns; stream patches | Same when wrapped; generic HTTP consumers differ | Local UI state can reduce events; domain state unchanged | Bound logs, batch deltas, keep hover/focus client-local |
| DOM patch fit | Native strength; hook lifecycle still matters | Reinitializers can conflict with patches | Shadow internals isolated; light DOM/attributes remain shared | Explicit ownership; never blanket-ignore server text |
| Latency | Local JS commands fast; domain events incur RTT | Local interaction immediate | Local interaction immediate | Immediate affordance + authoritative server acknowledgement |
| Themes | HEEx classes/CSS variables | Most portable token layer | Variables and parts, no arbitrary global CSS access | Semantic tokens shared, adapters map vendor tokens |
| Go/FastAPI | CSS reusable, Elixir rendering not | Excellent semantic HTML reuse | Excellent browser component reuse | Same CSS/contracts, backend-specific bindings |
| Distribution | Hex + npm assets or source registry | npm/CSS + template adapters | npm modules; careful SSR/upgrade policy | Hex components, browser asset entry, registry metadata |
| Updates | Dependency upgrades or source diffs | Track core and wrapper compatibility | Upgrades may alter internal rendering/parts | Versioned contracts and tested integration matrix |

Do not use LiveComponents just to hold trivial presentation state. Function components should cover almost all initial inventory; LiveComponents are appropriate for independently stateful complex forms/editors, not one process per task card.

## Source evidence and restrictions

Official pages inspected: AI Canvas homepage, FAQ, credits, pricing and repository LICENSE; shadcn AI Elements index; Petal homepage/license and alert dialog source; Salad storybook and dialog source; Fluxon homepage, installation, pricing and public modal docs; Doggo docs and dialog hook; Mishka repository/license; Basecoat dialog/select docs and select source; Web Awesome homepage/license; Preline homepage/LICENSE; HyperUI homepage/license; daisyUI homepage/license; PrimerLive repository/license; Lit shadow DOM docs and LICENSE; Phoenix JS interop and Hex package APIs.

Key source URLs:

- https://aicanvas.me/faq — free/premium distinction; actual MIT text still requires preserving notices.
- https://github.com/aicanvas-me/aicanvas/blob/main/LICENSE
- https://ui.shadcn.com/docs/ai-elements
- https://petal.build/license
- https://github.com/petalframework/petal_components/blob/main/lib/petal_components/alert_dialog.ex
- https://salad-storybook.fly.dev/welcome
- https://fluxonui.com/pricing
- https://fluxonui.com/components/modal
- https://hexdocs.pm/doggo/readme.html
- https://github.com/mishka-group/mishka_chelekom
- https://basecoatui.com/components/dialog/
- https://basecoatui.com/components/select/
- https://webawesome.com/
- https://github.com/htmlstreamofficial/preline/blob/main/LICENSE
- https://hyperui.dev/
- https://daisyui.com/
- https://github.com/ArthurClemens/primer_live
- https://lit.dev/docs/components/shadow-dom/
- https://hexdocs.pm/phoenix_live_view/js-interop.html
- https://hex.pm/api/packages/phoenix
- https://hex.pm/api/packages/phoenix_live_view

External pages may change and contain third-party media. No external media, avatars, fonts or icon packs are loaded by the prototype.
