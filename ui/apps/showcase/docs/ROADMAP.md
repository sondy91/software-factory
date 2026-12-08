# Roadmap and release gates

## Phase 0 — Validate this experiment

Run the included browser suite on unrestricted Chromium; capture desktop, light, mobile and gallery baselines. Add axe checks and manual screen-reader checks (NVDA/Firefox and VoiceOver/Safari). Test focus through actual server patches, navigation and reconnect. Check both dark/light contrast numerically, including warning colors and disabled states. This prototype has not passed those release gates.

## Phase 1 — Select a reusable foundation

Integrate the same plan/tool/approval flow separately with current Petal and Doggo. Compare attribute/slot composition, patch behavior, bundle bytes, design-token mapping and development effort. Add a Basecoat wrapper only if generic HTML/Go/FastAPI consumers are a real first-release requirement. Reuse standard controls from the winner. Assess contributing AI domain components upstream before creating another full UI ecosystem.

## Phase 2 — Production domain contracts

Persist runs and approvals; scope each authorization to action ID/hash/actor/expiry, audit decisions and reject replay. Implement state recovery by cursor and multi-client synchronization. Separate demo fixture state from package state. Batch model deltas, keep output bounded, sanitize any rendered Markdown, redact credentials and add streaming backpressure. Add queue/subagent/retry/failed states and performance budgets. Design reasoning panels for explicit agent activity summaries, not assumed access to hidden model reasoning.

## Phase 3 — Package and document

Extract a Hex package, portable namespaced CSS and optional hook entry. Add global attributes, documented variants/sizes, localization and RTL. Publish a versioned component manifest and deterministic Mix installer with previewable diffs and checksums. Document required hooks and DOM ownership beside each example. Add compatibility CI against supported Phoenix/LiveView and browsers. Add update guides for generated source; measure effort on real upgrades.

## Phase 4 — Rich developer tools

Add code/diff with an audited engine and lazy imports, file navigation, command palette from the chosen primitives, token/context metrics, accessible charts with data tables, and optional full terminal. Benchmark 1k/10k log lines, slow connections, disconnect mid-approval, multiple tabs and server restart. Only virtualize after measuring a concrete limit.

## Phase 5 — Open source

Choose a project name after repository/domain/trademark checks. Keep original project code MIT or Apache-2.0 as selected by the maintainer. Review all transitive licenses from exact locked/vendored versions, preserve notices, generate an SBOM and dependency advisories report. Exclude premium source, unlicensed assets and ambiguous redistribution terms. Establish contribution guidelines, security reporting, maintenance policy, release cadence and visual regression review. A polished maintained ecosystem is ongoing product work; seven components demonstrate feasibility, not production completeness.


## Foundation update 0.6

Petal is now integrated for selected controls and chat. Next: run the supplied browser suite, inspect light/dark and mobile Storybook canvases, then migrate additional controls one family at a time. Add command/combobox and notification families only with their hooks, icon coverage and keyboard tests. Preserve agent/session contracts while replacing rendering primitives.


## Session controls update 0.7

Cancel/retry, bounded steering, scoped permission responses, action receipts and shared reconnect snapshots are implemented as simulations. Next: subagent activity. Browser focus/layout validation and real harness capabilities, authorization and durable receipts remain required before production integration.


## Factory coverage 0.8

All entries in the initial component backlog have prototypes: 24 components and 3 compositions. Next prioritize browser/visual/accessibility verification and real authenticated harness events, durable state, session/subagent identity and telemetry correlation. Prototype coverage is distinct from production readiness and library release completeness.


## Delivery workflow update 0.9

Four new prototype families cover delivery inspection: task queue, attempts, artifacts and verification checks. Prioritize browser verification and an authenticated shared session/attempt event adapter before real scheduling, downloads or release actions. See WORKFLOW.md.


## AI pattern update 0.10

The six planned gallery entries now track structured clarifications, advanced tables, responsive navigation, menus/popovers, resizable workspaces and bounded streamed responses. Prototype coverage of shadcn AI patterns remains partial in several areas; REFERENCE-COVERAGE.md is the explicit mapping. Browser access is blocked here, so real visual/focus/accessibility validation remains a release gate.


## Factory controls update 0.11

Four planned entries became prototypes: questionnaire, advanced table, navigation sidebar and plain-text streaming response. Menus/popovers and resizable workspaces remain planned. Real authenticated/durable harness integration and browser/accessibility/visual validation remain separate release gates.


## Interaction foundations update 0.12

Menus/popovers and resizable workspaces finish the current tracked component backlog: 42 prototypes and 4 compositions. Prioritize permitted browser/accessibility/visual QA, a shared real session event adapter (logs/traces/chat/tool events), and durable authenticated approvals. Next UI work should compose a deep session workspace and explicit message retry/fork actions rather than expand decorative widgets. See INTERACTIONS.md for ordered completion targets.


## Session observation update 0.13

The observation workspace composes conversation, timeline, trace, payload and stdout/stderr through a bounded fixture adapter. Next implement a real authorized session catalog/read-only harness transport with durable cursor recovery and backpressure, run browser/a11y validation, then connect durable authenticated approvals and steering. Current counts are 43 component prototypes and 5 compositions; broad prototype coverage still leaves these integration/release gates.


## Message actions update 0.14

Message actions and local source-bound follow-up drafts now augment the observation workspace. Real authorized harness events, durable cursor recovery, browser/accessibility verification and durable approvals remain the next priorities. Retry/fork require real backend identity/action contracts; they are not simulated as successful executions. Audited rich response rendering is a useful later component enhancement.


## Rich response update 0.15

Rich response now provides an allowlisted Markdown subset, bounded parser conversion and formatted streaming. Next prioritize permitted browser/a11y verification, concurrent parse/highlight measurements and real authorized harness events with durable replay. GFM tables, diagrams, real retry/fork and further surface area remain lower priority than these contracts/readiness checks.


## Darkhold entry update 0.16

Darkhold entry building blocks and eight palette choices now have examples. Prioritize browser/visual/accessibility QA and real authentication/SSO in the consuming application, while preserving shared generic input/button APIs. The sample login does not protect factory routes. Real authorized harness/session integration, durable state and release audits remain pending.

## Current foundation coverage (v0.21)

22 primitives have standalone APIs, gallery examples and Storybook coverage. The next base-component candidates are alert, breadcrumb, toggle group, field group, scroll area, semantic table and sheet. Reuse existing rendering/behavior where possible and add consumer migrations before growing new factory compositions. Browser and accessibility release gates above remain open.

## Structure foundation coverage (v0.22)

29 primitives now have standalone APIs and gallery/Storybook coverage. Next: alert dialog, button group, input group and slider. Track multiple/async combobox and numeric-stepper work as extensions, avoiding duplicate coverage counts for capabilities already supplied by native inputs. Browser release gates above are still open.

## Audited choice extensions (v0.24)

Multiple and remote search now extend the existing combobox. The curated set remains 33 primitives; logo/loading/theme picker are also already implemented outside that count. Prioritize browser acceptance, real reconnect and assistive-technology testing, then production data-source adapters and the remaining numeric-stepper extension. Long-running external searches need a task/cancellation integration beyond the current bounded LiveView reply contract.


## v0.25 baseline closure

56 curated primitives now have public APIs and specimens. Finish real browser keyboard/focus, mobile/theme/reduced-motion, upload and reconnect acceptance before treating this as a release-ready library. Wire production data/persistence/storage through caller adapters. Nested menus, hover cards, richer calendars, drag/drop and virtualization remain needs-based extensions; see FOUNDATION-COMPLETION.md.
