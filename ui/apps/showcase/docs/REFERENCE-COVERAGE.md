# Reference coverage and remaining work

Status updated 17 November 2026; initial public reference pages inspected 15 November; questionnaire/table/sidebar references rechecked 17 November. This is a mapping of factory-relevant patterns, not a claim to have ported either entire catalog. All implemented entries are prototypes; no production-ready entries exist.

## shadcn AI Elements

| Reference pattern | Liveforge mapping | Coverage / remaining boundary |
| --- | --- | --- |
| Chain of Thought | execution_timeline, trace | partial — Caller-visible activity summaries; no special streamed summary wrapper. |
| Chat | chat_thread, streaming_response | partial — Bounded plain-text simulator and node-local cursor recovery; real providers and safe Markdown remain future work. |
| Checkpoint | checkpoint | prototype — Revision-checked demo turn restore; no workspace/Git rollback. |
| Confirmation | approval, intervention_controls | prototype — Scoped simulator; production authorization and durable receipts absent. |
| Context | context_metrics | prototype — Caller-reported token/cost metrics; no model-pricing inference. |
| File Tree | file_tree | prototype — Native nested lists; not a full IDE tree keyboard widget. |
| Inline Citation | inline_citation | prototype — Native keyboard/click disclosure; in-flow rather than hover-only. |
| Message | chat_thread | partial — Read-only scoped session turns plus original chat; message retry/fork and multimodal patterns remain. |
| Model Selector | advanced_forms, prompt_input | prototype — Known fictional options; real provider authorization absent. |
| Plan | plan | prototype — Ordered visible plan and status states. |
| Prompt Input | prompt_input, attachments | prototype — Local receipts and known sample references; no actual uploads/provider calls. |
| Queue | task_queue | prototype — Inspection/filtering; actual scheduling and reordering absent. |
| Reasoning | trace, execution_timeline | partial — Public agent activity only; no access to hidden model reasoning implied. |
| Sources | sources | prototype — Caller-supplied provenance; only exact internal routes are clickable. |
| Stack Trace | stack_trace | prototype — Escaped supplied frames/snippets; no file reads or IDE commands. |
| Subagent | subagent_activity | prototype — Bounded parent/delegate presentation; real identity adapter absent. |
| Suggestion | suggestions | prototype — Known enabled suggestions prefill without submitting. |
| Task | agent_card, plan, execution_timeline | prototype — Native domain primitives; not a line-for-line React API port. |
| Terminal | log_viewer, output_controls | partial — Bounded output and historical export; no interactive PTY. |
| Test Results | test_results, verification_checks | prototype — Suite/test failures and conservative check aggregation. |
| Tool | tool_panel, event_inspector | prototype — Escaped input/result inspection; real harness adapter absent. |

## General shadcn controls

| Family | Current adoption | Next work |
| --- | --- | --- |
| Buttons, progress, chat, alert dialog, command, combobox, toast | Selected public Petal primitives and required hooks integrated | Browser/focus/patch validation; no separate duplicate React implementation |
| Attachment, code block, trace | Dedicated native components in the catalog | Real uploads, large datasets and broader language support |
| Table and pagination | Public Petal data table/state/list engine in event mode; sorting, search, page size and paging wired | `data_table` prototype; database adapters, selection and browser QA remain |
| Sidebar/navigation | Fixed route navigation, active state and native mobile disclosure | `navigation_sidebar` prototype; keyboard/responsive rendering still browser-unverified |
| Context menu and popover | Public Petal context menu plus named native popover with positioning hook | `overlay_primitives` prototype; browser focus/patch verification remains |
| Hover card, sheet/drawer | Public Petal modules available but not adopted | Add only when a factory flow needs them |
| Questionnaire / structured questions | Typed choices/text, validation, current ID/revision, completed receipt and reset | `questionnaire` prototype; real agent clarification adapter remains |
| Resizable panels | Public Petal controller with scoped reset/context adapter | `resizable_workspace` prototype; browser and persisted layout remain |
| Calendar/date picker, OTP, carousel, slider, avatar, skeleton and other general controls | Several corresponding Petal modules are present; that does not make them integrated Liveforge components | Adopt selectively when a real factory flow needs them |

## AI Canvas

| Reference | Decision |
| --- | --- |
| Free Glass AI Composer | Independently implemented prompt-input pattern: neutral focus surface, native model select, preview search flag, sample attachment chips. React/Motion internals, image upload/background, branded colors and upstream icons are excluded. |
| Free AI Job Cards and other decorative stacks/widgets | Inspected as possible inspiration; no source copied. Existing task cards cover current factory needs; swipe/drag decks are not implemented. |
| Free Andromeda Legacy / other free standalones | Potential future source after item/asset review; no claim of full-system adoption. |
| Premium agent plan, checkpoint, activity, diff review, cost flow and Andromeda Pro | Proprietary source excluded. Existing original components implement common domain patterns; they are not copies or complete ports of those premium components. |
| AI Canvas icon styles | Separate proprietary-license terms even where free to use; none included. Existing MIT/ISC icon subsets remain. |

The gallery now has 51 component prototypes, six compositions and no remaining planned cards in this backlog. The controls added in v0.11 and v0.12 are prototypes, not production-ready features. `registry/reference-coverage.json` carries this mapping for coding agents. No marketing, 3D, shader or premium component is implied to be implemented.


## Session observation 0.13

The new session_conversation component and session_observation composition correlate existing viewers through one bounded fixture snapshot. This improves Message/Tool/Terminal inspection, but does not implement a real provider stream, interactive PTY or durable event backend. See OBSERVATION.md.


## Message actions 0.14

`message_actions` supplies local copy, inspection and follow-up preview preparation. This extends Message coverage while real retry/fork/branch execution remains absent. See FOLLOWUP.md.


## Rich response 0.15

`rich_response` extends Message/Chat presentation with bounded Markdown text/code, exact local links and literal fallback. The streaming simulator now demonstrates open/closed fences. Images, arbitrary external links, full GFM, provider transport and browser readiness remain outside this prototype.


## Darkhold entry 0.16

The palette picker, original logo, accessible spinner, field/button wrappers and login preview now have individual examples. The login screen composes shared primitives; real authentication is absent. See DARKHOLD.md.
