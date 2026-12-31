# Agent Guild — Gamified Agent Orchestration & Personal Progression

> **Status:** Product concept / implementation planning brief
> **Target:** Existing self-hosted software factory (current working name: Darkhold; **product naming is unresolved**)
> **Prepared:** November 23, 2026
> **Primary goal:** Preserve the vision and turn it into an incremental, testable backlog without distracting from the existing Linear → agent → GitHub PR MVP.

---

## 0. Instructions for the implementing agent

You are working in an **existing** software factory project, not starting a new one. This document is a proposed product direction and implementation brief.

1. **Inspect first:** Read the repository architecture, `AGENTS.md`, relevant docs, API definitions, existing event/job/agent models, UI, test setup, and the existing Linear or GitHub backlog. Confirm which parts are implemented. Do not assume the architecture described below already exists.
2. **Preserve the current MVP:** The immediate core workflow remains **Linear issue → queued execution → isolated worker → branch/worktree → tested changes → GitHub PR ready for human review**. Do not replace it with an RPG system.
3. **Plan before implementing:** Convert this brief into a small number of epics and clearly scoped, dependency-aware Linear issues (or the project's existing tracking system). Reconcile duplicates and existing work rather than creating redundant tickets. If the project has no issue integration, create an equivalent Markdown backlog in the repo.
4. **Separate confirmed requirements from proposals:** The direction below is intentional; names, mechanics, UI concepts, exact scoring weights, and technical details are **proposals** to validate. Record any major decisions in an ADR or issue.
5. **Deliver a thin vertical slice first:** Prefer verified execution events → a persistent agent identity → one real quest → evidence-backed completion → a modest UI. Avoid building an entire RPG before the underlying software factory works.
6. **Keep autonomy bounded:** Never broaden agent permissions because of levels, achievements, or equipped skills. Human approvals remain required for sensitive operations and standard PR review/merge policies.
7. **Do not silently deploy, rename the product, purchase services, or create accounts.** Follow the repo's contribution, approval, and deployment practices.
8. **Report back** with what exists, proposed epics/tickets, dependencies, decisions needing input, and a recommended first sprint. Do not pretend a ticket is complete until code and acceptance tests prove it.

### Suggested copy/paste execution prompt

> Read `AGENT_GUILD_IMPLEMENTATION_PLAN.md` as a product planning brief for our existing software factory. Inspect the repo and current backlog first. Identify existing functionality, gaps, and architecture constraints. Create a prioritized, dependency-aware implementation plan and ticket breakdown for an **evidence-based gamified agent orchestration layer** that can later support personal goals/habits. Preserve the existing Linear-to-GitHub coding-factory MVP and security boundaries. Propose the smallest vertical slice, measurable acceptance criteria, a data/event model, tests, and UX milestones. Create Linear issues only if our established integration and permissions allow it; otherwise write backlog files. Do not implement everything at once or refactor unrelated systems.

---

## 1. Product vision

Build a **serious agent orchestration platform with an optional, polished game-inspired interface**, where meaningful work feels like developing an RPG guild over time.

- Agents are persistent **workers/characters** with identities, roles, histories, specialties, validated capabilities, and accomplishments.
- Real user tasks are **quests**; related work forms **campaigns**; collaborating agents form **parties** or teams.
- The environment gradually evolves as meaningful goals are accomplished, not as tokens are burned.
- Users can operate from a **straightforward productivity UI** or a more immersive, dark-fantasy **guild/fortress UI**. Both operate on the exact same backend state.
- Start with software engineering and later support **personal assistant workflows**, learning, habits, fitness, reading, household planning, finances, and other opt-in domains.
- The system remains useful even with the entire game layer disabled.

**Design principle:** _The game should reward real work; it must not become the work._

### Experience examples

- A Builder completes a feature with satisfied acceptance criteria, passing tests, approved review, and merged PR. The system records a verified accomplishment and progress toward a relevant specialization.
- A Reviewer develops a **demonstrated** review record by finding confirmed bugs and helping prevent regressions—not by making many review comments.
- Several workers collaborate on a release campaign. An earned achievement summarizes the release's validated outcome rather than counting each tiny PR.
- An infrastructure worker repeatedly encounters Helm failures. The system **suggests** a Helm troubleshooting skill for evaluation. If tests demonstrate benefit, it is added to the worker's available toolkit **subject to explicit permissions**.
- A personal quest to read more recognizes actual reading sessions or completed milestones, while encouraging recovery after missed days rather than punishing lapses.

### Product positioning

This is **not** a pixel-art office simulator or Tamagotchi clone. Inspiration comes from playful, memorable branding and persistent character relationships, but visual direction is closer to a premium dark-fantasy strategy/management interface. The software factory should be the genuinely useful product underneath.

---

## 2. Explicit product requirements

### A. Persistent agent identity

Each logical agent has a stable ID independent of its underlying LLM, runtime, session, or host. Proposed fields:

- Name, visual identity/avatar, class/role (Builder, Architect, Researcher, Reviewer, Operator, etc.).
- Assigned projects, authorized tool and skill inventory, configured runtime/model profile.
- Execution and collaboration history, verified accomplishments, domain-specific mastery, notable lessons/knowledge references.
- Reliability and performance metrics with sample size, time window, and evidence provenance.
- Status (available, assigned, working, blocked, awaiting approval, inactive).

**Critical:** Upgrading from one model to another **must not erase the worker's history**. Character identity and progression attach to the logical agent; model/run metrics remain separately attributable so comparisons are honest.

### B. Quests, campaigns, parties, and artifacts

- **Quest:** A unit of desired outcome with an owner, acceptance criteria, source (Linear/GitHub/user), domain, verification policy, status, evidence, and associated agents/runs.
- **Campaign:** A feature, release, project, initiative, or personal goal grouping related quests and milestones.
- **Party:** A temporary team of agents cooperating on an outcome, with distinct responsibilities and per-agent contribution evidence.
- **Artifact:** A concrete reusable outcome (validated workflow, approved skill, tested solution, runbook, release, document, or knowledge item). An artifact is **not automatically a permission grant**.
- Support source links and stable IDs for deduplication, not simply free-form labels.

### C. Independent evidence and validation

Progression is computed from **trusted, verifiable outcome events**, not self-reported agent narratives. Examples:

- Acceptance criteria verified; quality gates passed; PR reviewed and merged; release built/deployed; post-merge validation completed.
- For personal goals: explicit user confirmation or a carefully permissioned source integration, with provenance and a manual correction path.
- Retain supporting evidence references (PR, commit, CI run, approval, release, user attestation), timestamps, verification policy version, and evaluator identity.
- Never equate a green test suite alone with feature correctness: tests must be relevant to acceptance criteria and review context.

### D. Meaningful progression, not activity farming

Potential layers:

1. **User progression:** Real user goals, project launches, learning, completed habits/milestones.
2. **Agent mastery:** Proven performance in a domain, supported by quality and reliability evidence; not a claim that an LLM has intrinsically grown smarter.
3. **Guild/organization progression:** Team achievements, releases, campaigns, accumulated reusable capability.

Rules:

- Do **not** award meaningful XP for token count, raw tool calls, message count, elapsed runtime, lines of code, PR count alone, or arbitrary streaks.
- Tie primary rewards to **distinct validated deliverables**; one feature split into 50 one-line PRs must not generate 50 feature rewards.
- Award incremental checkpoint progress at most once per **outcome + criterion + policy version**. Use idempotent accounting keys.
- Support review adjustments, retractions/reverts, duplicate detection, reopened quests, and replay-safe event handling.
- Quality, impact, and complexity can inform recognition, but should be auditable and resistant to manipulation. Start with transparent rules; do not invent opaque LLM-generated scores as ground truth.
- Avoid rewarding dangerous shortcuts: skipping tests or approvals must never advance progression.
- No punitive personal-habit streak loss, shame loops, or pressure to manufacture activity.

### E. Agent specialization, skill discovery, and equipment

- **Class** is a useful persona and capability grouping; it must not be authorization.
- **Skill tree** displays demonstrated specialties and available, tested skills.
- **Equipment** is a presentation metaphor for versioned, reusable tool/skill bundles and integrations.
- **Discovery** offers relevant capability suggestions based on unmet needs (e.g., recurrent Helm failures), with provenance and proposed tests.
- Skills should go through explicit evaluation and approval before activation. Allow rolling back a skill version; record measured effect on task completion, cost, latency, regressions, and operator interventions.
- Separate _can discover a capability_, _can request activation_, and _is authorized to use it_.

### F. Two UX modes backed by the same API

**Functional mode:** Fast, accessible dashboard for queues, costs, execution traces, PRs, approvals, and tasks.

**Immersive mode:** Optional visually rich guild/fortress metaphor. Potential locations:

- **Forge:** Create/configure agents, skills, tools, and specializations.
- **War Table:** Quests, campaigns, task decomposition, live execution, and team coordination.
- **Archives:** History, validated accomplishments, reusable knowledge, and discoveries.
- **Observatory:** Research, experiments, learning, and skill evaluation.
- **Sanctuary:** Opt-in personal habits, wellness, reading, household and life goals.

These names are **design placeholders**, not a commitment to literal 3D navigation. Favor responsive, polished app screens with restrained motion and optional reduced-motion settings. Not pixel art. Avoid confetti for trivial events.

### G. Future personal-assistant domains (not MVP)

The same quest/progression infrastructure should later support:

- Habit building: reading, exercise, learning, household routines.
- Personal project planning and learning paths.
- Calendar/email organization and drafting; scheduled briefings or follow-ups.
- Read-only finance insights, goals and milestones (no unauthorized transactions).
- Discovery of relevant tasks or suggested routines, always user-controlled.

Personal workflows have different verification, privacy, and reward policies from software tasks. Use **domain plugins/adapters** rather than hard-coding habits inside the coding-agent orchestrator. No automatic monitoring of personal data without explicit opt-in.

---

## 3. Target architecture (adapt to what already exists)

The existing **Go orchestration backend** remains the source of truth for users, agents, jobs, permissions, approvals, and execution state. Introduce the progression layer as an additive bounded context/service/module, not as a replacement for the orchestrator.

```text
Linear / GitHub / schedules / user commands / authorized integrations
                            |
                            v
             Existing Go orchestration core
       (queues, runs, workers, security, policies)
                            |
             Durable domain/outcome events
                            |
                            v
             Evidence + verification module
          (provenance, dedupe, quality checks)
                            |
                            v
              Progression / achievement engine
           (quests, mastery, rewards, history)
                            |
          --------------------------------------
          |                 |                  |
     Web dashboard    Desktop client      Future mobile
     Functional UI     Immersive UI        Approvals/status
          |
   Same authenticated APIs and event stream
```

A separate **local action broker** may eventually run on the desktop to access approved local files or apps on behalf of remote agents. It must independently enforce allowlists, user approval, scoping, identity, expiration, and audit trails; remote server access does not imply local system access. Tailscale or a comparably secure connection can provide transport, not automatic authorization.

Do not prematurely split into microservices. Modular Go packages + durable DB tables/events may be sufficient initially. Prefer existing DB, event delivery, and websocket/SSE conventions.

### Candidate domain model

| Concept                  | Essential fields (illustrative)                                                                |
| ------------------------ | ---------------------------------------------------------------------------------------------- |
| `AgentIdentity`          | stable ID, display name, role, avatar, owner, lifecycle state                                  |
| `AgentRuntimeAssignment` | identity ID, provider/model, host, effective capabilities, timestamps                          |
| `Quest`                  | ID, domain, source key, outcome ID, acceptance criteria, verification policy, state            |
| `Campaign`               | ID, goal, milestones, quest IDs, owner                                                         |
| `Contribution`           | quest ID, agent ID, run ID, contribution type, supporting evidence                             |
| `Evidence`               | evidence ID, type, external reference, verifier, timestamp, validity, privacy scope            |
| `OutcomeEvent`           | event ID, source, subject ID, type, occurred/recorded timestamps, schema version, evidence IDs |
| `ProgressionLedger`      | immutable award/reversal, dedupe key, subject, rule version, outcome ID, evidence IDs          |
| `Achievement`            | definition/version, eligibility criteria, recipient, awarded timestamp, evidence IDs           |
| `SkillEvaluation`        | skill/version, benchmark cases, results, approval state, permission scope                      |
| `Discovery`              | agent/user, proposed capability, cause, suggested evaluation, status                           |
| `DomainPolicy`           | domain ID, verification policy, reward semantics, privacy requirements                         |

Use exact schemas and names matching the current codebase if different. Prefer domain-specific evidence fields and safe references over duplicating private content.

### Event example (illustrative only)

```json
{
  "event_id": "evt-...",
  "event_type": "quest.validation_passed",
  "schema_version": 1,
  "occurred_at": "2026-11-23T00:00:00Z",
  "source": "github-ci-adapter",
  "subject_id": "quest-123",
  "outcome_id": "feature-456",
  "actor_id": "agent-789",
  "evidence_ids": ["ci-run-abc", "acceptance-check-def"],
  "correlation_id": "run-ghi"
}
```

### Core engineering constraints

- **Identity:** Agent identity is stable across runs, sessions, model switches, host changes, and restarts.
- **Durability:** Persist before broadcasting; recover cleanly from crashes, retries, delayed events, duplicates, and out-of-order arrival.
- **Idempotency:** Deduplicate inbound events and award rules; never grant twice for a retried webhook or repeated PR sync.
- **State:** Explicit quest lifecycle, valid transitions, cancellation, reopen/revert semantics, and manual reconciliation.
- **Evaluation:** Independent policy-driven validation; trace back to evidence and rule versions; reversible accounting ledger.
- **Security:** Least privilege; local/remote execution isolation; approval gates; scoped secrets; audit trail; tenant/user isolation if relevant.
- **Privacy:** Personal domains separate from project telemetry with access controls, retention, user-controlled deletion, and opt-in integrations.
- **Performance:** Event ingestion must not block or materially slow the existing coding workflow; UI subscribes to stream/snapshots.
- **Extensibility:** Domain adapters and versioned definitions; no model/provider lock-in.

---

## 4. MVP slice and implementation phases

### Phase 0 — Repository discovery and backlog reconciliation (do first)

**Outcome:** An accurate architecture map and implementation backlog, with scope limited to supporting the current software factory MVP.

- Find existing job events, agent records, Linear/GitHub integrations, validation gates, persistence, UI, and auth.
- Identify a stable `agent_id`, `job_id`, and source/outcome mapping—or define migrations if absent.
- Note blockers in reliable evidence (CI status, review, merge) before inventing progression.
- Record whether the current project already supports browser and/or desktop clients.

**Done when:** Existing system inventory, dependency graph, risks, ADR(s), and first sprint are documented.

### Phase 1 — Truthful orchestration telemetry and a real quest (first vertical slice)

**Outcome:** One existing Linear feature can show as a quest, run through an agent, and be marked validated based on evidence.

- Introduce or normalize durable, versioned events around task creation, assignment, run completion, checks, approvals, PR creation/merge, and feature validation.
- Map a Linear issue or Github issue to a quest with stable outcome ID, criteria, and evidence.
- Provide a read API and event stream for quest state, contributions, and evidence.
- Keep the existing job pipeline unchanged aside from additive instrumentation.

**Done when:** One real feature can be traced from issue to tested/merged outcome; replays and retries do not duplicate state.

### Phase 2 — Persistent agent roster and functional UI

**Outcome:** The user can see a persistent worker roster, each worker's ongoing tasks and completed work, with history preserved after model changes.

- Agent profiles: display name, role, status, specialization metadata, avatar placeholder, provider/model assignments.
- Quest/campaign overview; detail views for evidence, logs, cost, timing, approvals, and PR links.
- Human decisions remain obvious and accessible in the UI.

**Done when:** Replacing an agent's model/runtime doesn't reset its identity or accomplishments; mobile-sized screens remain usable.

### Phase 3 — Evidence-backed progression prototype

**Outcome:** A small, transparent reward system recognizes validated outcomes, not busywork.

- Introduce policy versions, deduplication, immutable award ledger, reversal/recalculation handling, and audit logs.
- Begin with 2–4 achievements or mastery signals such as `First Verified Feature`, `Release Contributor`, `Reliable Reviewer` (only with sufficient evidence), or `Validated Skill Adoption`.
- Display an accomplishment timeline and optional progression visuals; no complex loot economy required.
- Include a fixture/test scenario where 50 one-line PRs tied to one feature do **not** inflate feature XP.

**Done when:** Progress can be reconstructed from evidence, and duplicate/reopened/reverted events produce correct results.

### Phase 4 — Optional immersive guild experience

**Outcome:** A tasteful dark-fantasy interface layer over stable backend services.

- Design system: dark fortress/forge, subtle magical or technological accents, readable layouts, polished character portraits, responsive animations.
- Screens: Guild Roster, Quest Board/War Table, Agent Profile/Skill Tree, Archives/Achievements.
- User-selectable simple vs immersive views, plus reduced-motion and accessible keyboard support.
- Do not require the immersive UI to approve critical work or debug failures.

**Done when:** Users can complete the same key flows through either UI mode without state divergence.

### Phase 5 — Skill discovery and verified capability improvement

**Outcome:** Workers can identify potentially helpful skills and request evaluation; upgrades are justified by tests.

- Observe recurring failures or missing capabilities and propose skills with a reason.
- Benchmark proposed skill against baseline on representative tasks; compare quality, latency, cost, failures, and review interventions.
- Version, approve, activate, and roll back capabilities explicitly; maintain separate permissions.

**Done when:** Skill recommendations can be accepted/rejected with traceable benchmarks and no implicit permission escalation.

### Phase 6 — Personal assistant domains (opt-in, after foundation)

**Outcome:** Personal habits/goals and software quests share a presentation and progression framework without sharing inappropriate verification rules or private data.

- Define domain plugin contract, per-domain event/evidence schema, retention/access controls, and user attestation.
- Pilot one low-risk domain (e.g., reading or learning) before finance/email.
- Optional reminders and suggestions; no penalties for missed days; no automatic task creation without clear user intent.
- Calendar/email/finance integrations are future adapters and require consent and narrow scopes.

**Done when:** A personal goal can coexist with coding campaigns, with correct isolation and independently configurable rewards.

### Phase 7 — Desktop/local companion and cross-device experience (later)

**Outcome:** A remote agent engine and a client-side app are one platform with independent security boundaries.

- Use shared authenticated API/event stream for web, desktop, and future mobile.
- Local action broker only if a concrete need justifies it; explicit user consent and granular permissions.
- Support offline/read-only cached state where useful, reconnect and event cursor recovery, and clear audit/approval experiences.

**Done when:** A client can safely reconnect to the remote system, see accurate state, and request narrowly authorized local operations.

---

## 5. Proposed Linear epics and ticket-ready slices

These are **draft work items**. The agent should merge/split based on existing issues and project architecture, not blindly create all of them.

| ID    | Epic / ticket                                                       | Priority | Depends on | Acceptance criteria (summary)                                        |
| ----- | ------------------------------------------------------------------- | -------- | ---------- | -------------------------------------------------------------------- |
| AG-01 | Map current event/job/agent model and Linear→PR workflow            | P0       | None       | Architecture, gaps, risks documented; no implementation assumed      |
| AG-02 | Define versioned outcome and evidence event contract                | P0       | AG-01      | Schemas, provenance, idempotency keys, replay rules tested           |
| AG-03 | Emit durable job/PR/check/review/merge events                       | P0       | AG-02      | Existing flow unchanged; event persisted and replayable              |
| AG-04 | Introduce quest mapping for an existing Linear issue                | P0       | AG-02/03   | Stable source/outcome IDs, criteria, status and evidence API         |
| AG-05 | Build proof-of-work/evidence verifier                               | P0       | AG-03/04   | CI/PR/review evidence attributed, invalidation handled               |
| AG-06 | Persistent logical agent identity across model/session changes      | P1       | AG-01      | History and role survive runtime/provider switch                     |
| AG-07 | Read APIs + event stream for roster, quest, and validation history  | P1       | AG-04/06   | Authenticated read API, pagination, reconnect tests                  |
| AG-08 | Minimal functional Quest Board and Agent Roster                     | P1       | AG-07      | One real issue→PR visible; approvals accessible                      |
| AG-09 | Versioned progression policy and append-only award/reversal ledger  | P1       | AG-05      | Auditable, idempotent, reproducible scoring                          |
| AG-10 | Anti-gaming tests: split PRs, retries, revert/reopen, weak evidence | P1       | AG-09      | No reward inflation; corrections documented                          |
| AG-11 | Basic achievements and agent accomplishment timeline                | P2       | AG-09      | 2–4 evidence-grounded achievements; provenance view                  |
| AG-12 | Visual identity and optional immersive guild design prototype       | P2       | AG-08      | Dark-fantasy, not pixel art; accessibility/reduced motion            |
| AG-13 | Guild Roster / War Table / Archives UI MVP                          | P2       | AG-11/12   | Uses same APIs as functional mode; feature parity for critical flows |
| AG-14 | Skill discovery proposals and evaluation workflow                   | P2       | AG-05/06   | Evidence and tests before approval; no permission escalation         |
| AG-15 | Domain adapter interface + opt-in reading/learning pilot            | P3       | AG-09      | Human attestation, per-domain privacy/reward rules                   |
| AG-16 | Desktop client architecture and local broker security ADR           | P3       | AG-07      | API/security contract, threat model; no premature implementation     |

**Suggested first sprint:** AG-01, AG-02, and—if the coding factory MVP is sufficiently stable—the narrowest parts of AG-03 and AG-04. Do not prioritize the RPG UI over working, secure execution.

---

## 6. Illustrative progression policy (not final tuning)

For a single feature-sized quest, potential checkpoints could be:

| Checkpoint                           | Illustrative allocation | Minimum proof                                       |
| ------------------------------------ | ----------------------: | --------------------------------------------------- |
| Acceptance criteria validated        |                     30% | Criteria-specific verification/review               |
| Automated tests and checks pass      |                     20% | CI or trusted local test evidence                   |
| Code review completed                |                     20% | Recorded approval or documented accepted equivalent |
| Feature PR merged                    |                     20% | Authoritative repository event                      |
| Post-merge or integration validation |                     10% | Trusted verification after merge                    |

**Important caveats:** This table describes _possible progress checkpoints_, not a universal objective quality score. For large work, link milestones to one parent outcome. Avoid rigid incentives to create tests of poor quality, approval rubber-stamping, or unnecessary PR splits. Actual mastery calculations may use validated completion rate, defect escape rate, rollback frequency, human corrections, and sample sizes. Keep quality feedback explainable and contextual, and only compute metrics from events the integration can truly verify.

### Required anti-abuse acceptance tests

1. One feature with fifty small PRs earns **at most** one feature-level completion reward.
2. GitHub webhook delivered three times produces one event effect and one award.
3. PR merged then reverted results in an appropriate reversal, warning, or pending-validation status under an explicit policy.
4. Re-running failing tests or using excess tokens cannot add mastery.
5. Swapping `model_a` for `model_b` does not reset `agent_id`, while individual run metrics still distinguish providers.
6. A skill discovery notification does not authorize new tools or secrets.
7. A user editing/correcting habit history is auditable and never punished with arbitrary negative XP.
8. Approval/verification cannot be spoofed by the agent's own generated explanation.

---

## 7. UX and world-building backlog / idea parking lot

These ideas should be **retained**, but are not prerequisites to the initial engineering milestones:

- Persistent named Wraith/Minion-like worker characters with distinctive roles and visual identity.
- A living fortress/guild environment that grows as verified capabilities and campaigns are completed.
- Cosmetic titles, collectible achievements, meaningful artifacts, and optional skill trees.
- Guild parties that gather around a shared quest; success credited to verified contributions rather than a blanket reward for merely joining.
- Major milestones represented as **boss encounters** or campaign finales, but always anchored in real features/releases/goals.
- Discovery moments (e.g., encountering a hard infra task reveals a relevant skill evaluation proposal).
- A visual activity feed for live workers, failures, approvals, and completed objectives, grounded in real events.
- Customizable immersive vs minimal UI, dark themes, restrained cinematic motion, and clear operational information.
- Potential long-term extension into a personal command center: reading, habits, training, household projects, finance planning, research, email/calendar briefs.
- Game experiences must be optional and should support people who want a fast, no-frills productivity workflow.

### Example journey

1. User assigns a Linear issue to a Builder, shown as a quest on the War Table.
2. Builder works inside an isolated execution environment and opens a PR.
3. Reviewer and CI validate the change; any blockers appear as real operational statuses.
4. PR merges; feature-level validation completes; immutable events record the evidence.
5. Agent profile gains a verified accomplishment; campaign progress updates.
6. The Archives preserves a useful solution/runbook for future agents.
7. A discovered need can suggest a _candidate_ skill for benchmark evaluation; user approves only after review.

---

## 8. Success criteria and measurements

Track both **work outcomes** and **experience quality**, separately:

**Operational effectiveness:** feature/quest completion rate, time from issue to verified PR, review rework rate, escaped defects, CI reliability, cost per verified outcome, human intervention frequency, recovery from failures, reverts.

**Agent quality:** outcomes verified per class/domain with sample sizes; baseline-vs-skill evaluation; incident rates; cost/latency; human corrections. Avoid deceptive single-number "intelligence" ratings.

**Product utility:** percentage of users who can understand what an agent is doing, approval latency, successful resumes after interrupted runs, time saved vs manual workflow, usage of standard vs immersive UI (without forcing either), qualitative satisfaction.

**Personal domain (later):** user-reported helpfulness and voluntary goal consistency; avoid turning health, reading, or finances into pressure or compulsion metrics.

Success means a user can **trust the system, understand progress, and enjoy using it**, while the underlying agent factory achieves real measurable outcomes.

---

## 9. Security, privacy, and authorization non-negotiables

- Policy engine owns authorization; XP, badges, roles, and skill equipment never grant privileges.
- No unsupervised spending, bank transfers, destructive changes, external messaging, public publishing, or deployment beyond established approvals.
- Workers execute in isolated environments and receive short-lived scoped credentials where possible; keep audit trails.
- Local desktop action broker is separately permissioned and defaults to no file/app access.
- Personal and professional data have distinct access scopes; define retention, export, and deletion semantics.
- Untrusted skills and third-party code require evaluation; never install or execute them merely because an agent recommended them.
- Keep a clear path to human control, pause, cancel, inspect, correct, and roll back.

---

## 10. Branding and names (unresolved)

- Working name **Darkhold** is a known Marvel term and should not be assumed suitable for public branding. Do not rename project code or domains automatically.
- Candidate direction: **Night Engine** (core runtime), **Dark Spire / Darkspire** (possible whole platform), or another original name inspired by a mythical forge/fortress. **Nidavellir** has an attractive mythological association but is difficult to pronounce.
- Branding reference: **Dusk Bot** for memorable character-led design and playful product identity. Borrow only the design lesson, not names, assets, characters, or pixel-art style.
- Existing Wraith/Minion and forged-fortress visuals are a design starting point, not immutable canon.
- Before public launch, separately check trademarks, existing software names, domains, and repository naming conflicts.

---

## 11. Inspiration and study references

Use these as inspiration, **not as implementation dependencies** or unverified feature claims:

- [Dusk Bot](https://dusk.bot/) — playful branding, team-of-agents framing, remote/self-hosted assistant concepts.
- [Dusk Bot GitHub](https://github.com/DuskBotAI/duskbot) — architecture to inspect.
- [Ravenspire](https://github.com/Kapala-Solutions/ravenspire) — RPG-flavored agent/session representation.
- [OpenVorld](https://github.com/DigitalDreams-Lab/OpenVorld) — agent crew and game-world concepts.
- [Agent Quest](https://github.com/Hin-Nattapat/agent-quest) — event-driven XP/achievements; evaluate anti-gaming limitations.
- [QuestChain](https://github.com/RayP11/QuestChain) — persistent worker/progression ideas.
- [Superpowers](https://github.com/obra/superpowers) — disciplined engineering workflows.
- [OpenSpec](https://github.com/Fission-AI/OpenSpec) — spec-driven feature planning.
- [GitHub Agentic Workflows](https://github.com/github/gh-aw) — repository-triggered automation patterns.
- [Agent Browser](https://github.com/vercel-labs/agent-browser) — browser automation/testing capabilities.
- [Activepieces](https://github.com/activepieces/activepieces), [n8n](https://github.com/n8n-io/n8n) — optional external integration/automation adapters; don't rewrite their feature set into the Go orchestrator.
- **Claude Code Buddy** leak discussions — persistent companion character inspiration, not a product architecture or licensing reference.

No external project has been adopted or installed by this document.

---

## 12. Open decisions / questions to record in backlog

1. What entity represents the canonical **outcome** across Linear issues, GitHub PRs, releases, and subtasks?
2. How are partial completions, cross-agent contributions, reviews, reverts, and long-running feature scopes verified?
3. Which reward mechanics should be public/visible vs internal quality statistics? Avoid a single easily gamed rank.
4. Are profiles per human user, per organization, or both? Who owns each agent's history?
5. Which existing event bus, DB, API, stream, and UI conventions should be reused?
6. How will skill evaluations be benchmarked and versioned? Who can approve their activation?
7. Where should the web UI end and a true desktop/local action broker begin?
8. Which personal domain is an appropriate, low-risk pilot? Reading/learning are preferable to financial account actions.
9. What visual design prototype best communicates premium dark fantasy without sacrificing an approachable, accessible productivity interface?
10. What product name is original and appropriate after trademark/domain checks?

---

## 13. Definition of success for the **first implementation milestone**

A user can create or import one real Linear/GitHub feature as a **quest**, assign it to a **persistent logical agent**, watch its actual execution and validation progress, inspect the supporting evidence, and see the resulting accomplishment **exactly once** after the defined criteria are satisfied. The system survives restarts and repeated events, does not change current permission/merge rules, and exposes this via a practical UI/API. The agent identity persists when its underlying model changes.

If this works well, the visual RPG progression and personal domains can be layered on top without re-architecting the core.

---

**Final product principle:** Build a trustworthy, persistent AI team that gets things done. Make achieving meaningful goals feel engaging, but never reward activity for its own sake.
