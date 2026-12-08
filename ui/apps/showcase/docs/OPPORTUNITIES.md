# Component opportunity matrix

Scores: usefulness/visual impact 1–5 (higher is better); complexity 1–5 (higher is harder). Priority reflects domain value, feasibility and current Phoenix gaps, not just visual novelty. “Existing” names generic equivalents; most libraries do not provide an integrated agent-domain contract. Every proposed domain implementation below is independent; no premium code is copied.

| Priority | Component / inspiration | Strategy | Use / impact / complexity | Existing Phoenix equivalent | License / decision |
|---|---|---|---|---|---|
| P0 | Agent execution card — AI Canvas/AI Elements task | HEEx + semantic status tokens | 5 / 5 / 1 | Cards/badges in Petal, Salad, Fluxon | Original MIT prototype; don't copy premium card source |
| P0 | Plan + progress — AI Elements plan; AI Canvas plan runner pattern | HEEx list + progress, PubSub state | 5 / 5 / 2 | Steps/timelines general equivalents | AI Canvas runner premium excluded; original plan implemented |
| P0 | Tool execution/results — AI Elements tool | HEEx details + escaped code/result slot | 5 / 4 / 2 | Disclosure/code shells | Original implemented; copied MIT code later requires notices |
| P0 | Human approval — confirmation | Native dialog + hook + server decision | 5 / 4 / 3 | Petal/Doggo dialogs; Fluxon commercial | Original demo implemented; production needs auth/scope/expiry/audit |
| P0 | Bounded logs — AI Elements terminal | LiveView stream + tail hook | 5 / 4 / 3 | Scroll containers; no full domain stream | Original implemented; read-only plain text, not a PTY |
| P0 | Message thread + streaming response | HEEx + batched text deltas; hook for scroll | 5 / 5 / 3 | Chat shells, standard input | Thread implemented; token-by-token model stream deferred |
| P1 | Activity orb / animated card — ambient AI Canvas motifs | Portable CSS only; decorative | 3 / 5 / 1 | Loading indicators | Original orbit implemented; no copied animation/source/assets |
| P1 | Task queue / status filters | HEEx + URL state + streams | 5 / 4 / 3 | Tables, tabs, pagination | Reuse MIT foundation, add domain state model |
| P1 | Context budget / token metrics | HEEx numeric text + meter | 5 / 3 / 2 | Progress/stat cards | Original metric specimen; estimate labeling required |
| P1 | Subagent activity + parent-child run | HEEx nested activity + collapsibles | 5 / 5 / 3 | Timeline/disclosure only | Original domain model; scale with pagination |
| P1 | Code block / diff | Server highlighting for snippets; lazy browser engine for large diffs | 5 / 5 / 4 | Code blocks, no complete review workflow | Audit chosen highlighter/diff license; no engine included yet |
| P1 | Command palette | Foundation primitive, client search + server action | 5 / 4 / 4 | Petal, Salad command | Reuse audited MIT primitive; do not invent ARIA widget |
| P1 | Navigation/sidebar | HEEx composition + responsive CSS | 5 / 4 / 2 | Petal/Salad/Fluxon | Basic original navigation implemented |
| P1 | Dialog/menu/popover | Native dialog where suitable; foundation composite menus + Floating UI if needed | 5 / 4 / 4 | Most existing libraries | One behavior owner per subtree; Fluxon redistribution excluded |
| P1 | Forms/advanced inputs | Phoenix forms + selected foundation; browser validation adjunct | 5 / 4 / 4 | Petal, Doggo, Salad, Mishka | Reuse; don't create parallel form API |
| P2 | File tree/navigation | Native nested lists/disclosure first; tree widget only for IDE keyboard behavior | 4 / 4 / 4 | Generic tree/navigation | AI Elements MIT patterns; original rendering |
| P2 | Model selector | Native select first; foundation searchable combobox later | 4 / 3 / 3 | All general libraries | Separate available choices from actual model authorization |
| P2 | Data tables | Server sort/filter/pagination + semantic table | 5 / 4 / 4 | Strong Phoenix options | Reuse foundation; virtualization only after performance evidence |
| P2 | Monitoring charts | HTML summary/table + lazy chart island | 4 / 5 / 4 | Salad/chart wrappers, external chart engines | Engine license required; never infer ApexCharts rights from an old MIT snapshot |
| P2 | Toast/notifications | Foundation live region + dismissal | 4 / 3 / 3 | Existing Phoenix libraries | Reuse MIT source; critical approvals persist inline |
| P3 | Full terminal/IDE | xterm/CodeMirror-like isolated browser island | 3 / 5 / 5 | External integrations | Separate dependency and security review; defer until real use case |

Proposed order: establish the P0 domain state contracts; run Petal versus Doggo integration tests; then add queue/subagent/diff workflows. General application primitives should mostly be adopted, not ported from React.


## Message actions update 0.14

`message_actions` is now a prototype: native copy/manual fallback, shared payload inspection and source-bound local follow-up preparation. Practical usefulness is high, complexity moderate, license original MIT with existing free Petal prompt/button reuse. Real retry/fork and backend steering remain unimplemented. The conversation actions slot supports composition without nesting interactive controls.


## Rich response update 0.15

`rich_response` is now a prototype using the existing MDEx Native parser and original escaped HEEx conversion. Usefulness high, complexity moderate, original MIT rendering with retained parser notices (MDEx MIT, Comrak BSD-2-Clause). Covers formatted text/code and safe streaming prefixes. Broader GFM, diagrams and real provider transport remain absent.


## Darkhold entry update 0.16

Six newly cataloged entries cover theme_picker, brand_logo, loading_indicator, form_field, button and login_form, plus a login_screen composition. Generic inputs/buttons/spinner reuse public Petal behavior already present; branding and preview composition are original. Real authentication/SSO and browser validation remain gaps, not implied features.
