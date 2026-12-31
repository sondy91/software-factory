# Operator console and authorization plan

Status: planning, 2026-11-13. This is a proposed direction for a single operator and the existing macOS evaluation, not a description of a deployed service. [AS-77](https://linear.app/austins-personal-workspace/issue/AS-77/research-and-plan-the-factory-operator-console) tracks this research and plan. The [source notes](research/operator-console-inspiration.md) distinguish observed product patterns from proposed adaptations.

## Purpose and current position

Austin should be able to answer: What is running? What needs my attention? What did the worker observe and propose? What exactly am I being asked to permit? What happened afterward? Routine work should be quiet; blocked, failed, uncertain and review-ready work should be visible with evidence.

The repository currently has a pinned Symphony evaluation, scripts for preparing one selected issue, operator-created commits, GitHub draft publication, local issue claims, worker reports and a bounded fresh-session continuation. It has no Phoenix application, deployed controller, durable application database, authenticated operator channel or general credential broker. The access experiment permits one fixed read; its same-user isolation is not proven. Continuation still needs operator reconciliation for final delivery. [Evaluation reference](AS-56-PREFLIGHT.md) and [access experiment](SCOPED-ACCESS.md) describe the gates and limits at the time of writing. For current operation, see the [service guide](FACTORY-SERVICE.md).

## Product direction

Think of a calm factory floor and a manager's inbox, not a wall of graphs. Use a compact, information-dense interface with clear labels, restrained color, strong typography and enough whitespace to scan. Reserve prominent color for genuinely actionable or uncertain conditions. The visual direction is proposed here; the AS-78 wireframe (draft, for Austin review) is recorded in [docs/wireframes/AS-78-operator-console.md](wireframes/AS-78-operator-console.md) with the Excalidraw board beside it. Austin creates and links the hosted visual design before AS-79 implementation.

1. **Needs attention:** a prioritized list of blocked work, access requests, failed checks, uncertain outcomes and draft PRs ready for review. Each item shows issue, run/attempt, reason, age and the next available action. Empty, stale and unknown states are explicit.
2. **Run detail:** issue and branch, current stage and freshness, a chronological timeline, worker summary and proposed improvement, test/CI evidence, and links to the matching Linear issue and GitHub PR. Show source and observation time; never present a stale snapshot as live fact. Keep raw logs behind an explicit local-only view with redaction and access controls.
3. **Decision detail, later:** exact actor/run, task, operation, resource, parameters, expiry, reason and evidence, alongside what approval permits. Distinguish approve once, deny and request changes only when implemented. A changed or expired request invalidates the decision. An improvement proposal is neither an approval nor a policy change.
4. **History, later:** decisions, outcomes and reconciliation events with linked evidence and actor identity. Keep security audit separate from worker-provided text and avoid secret-bearing payloads. Do not add charts or productivity scores until they answer a real operator question.

Inspirations are interaction patterns, not products to integrate: [Linear Inbox](https://linear.app/docs/inbox) for separating attention from general updates; [GitHub deployment reviews](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments) and [Buildkite block steps](https://buildkite.com/docs/pipelines/configure/step-types/block-step) for explicit waiting and review; [Temporal Web UI configuration](https://docs.temporal.io/references/web-ui-environment-variables) for separating a view from mutating controls; and [HashiCorp Boundary](https://developer.hashicorp.com/boundary/docs/overview/use-cases) for keeping credentials behind an access boundary. See the source notes for precise observations and limits. WorkOS Airlock is conceptual inspiration only; we will not integrate it.

For visual reference, the Linear Inbox page includes its priority-list screenshot; [Buildkite's build page](https://buildkite.com/docs/pipelines/build-page) shows a step navigator, selected detail panel and alternate views. Borrow the scan-and-inspect interaction, not their full feature sets or branding. The proposed factory layout and colors are still design choices for the wireframe.

## Proposed system boundaries

```mermaid
flowchart LR
    Operator["Austin: browser"] --> UI["Phoenix LiveView: operator console"]
    UI --> Query["Read model: provenance and freshness"]
    Query --> Records["Selected local run records"]
    Query --> External["Existing Linear and GitHub evidence"]
    UI -. "later: authenticated command" .-> Controller["Controller: validate and record decision"]
    Controller -. "later: scoped request" .-> Broker["Policy and credential broker"]
    Broker -. "approved operation only" .-> Provider["Protected service"]
    Worker["Isolated worker"] -. "untrusted request and report" .-> Controller
    Controller --> Audit["Redacted local decision history"]
```

The [diagram source](diagrams/operator-console-boundaries.mmd) is versioned with this document. Solid and dashed lines are proposed boundaries, not a claim that those integrations exist. Linear owns issue state; GitHub owns PR and CI facts; the controller owns its runs and decisions. A UI display or worker report is not authority to perform an action. Localhost, file permissions and a BEAM process do not by themselves authenticate the operator or isolate a worker running as the same user.

When actions are introduced, the controller must revalidate run identity, policy, exact target and inputs, expiry and current external state immediately before execution. Hard denials cannot be overridden by model judgment. Credentials stay with the broker or operator, not the model. Unknown outcomes stop for reconciliation; a request ID alone cannot guarantee exactly-once external effects. Natural-language or model-assisted policy is a later experiment, never a replacement for deterministic limits.

## Delivery phases

### 1. Read-only operator console — current phase

The [local Phoenix foundation and synthetic fixtures](../console/README.md) can be prepared while the wireframe is pending. Build the console interface from the user-approved Excalidraw wireframe, then add a narrowly scoped adapter for **explicitly selected** local run roots. Do not auto-discover arbitrary directories, start workers, mutate Linear/GitHub, approve requests or execute worker content. The console may open source links but must not fetch or display credentials, raw transcripts, or unsanitized logs by default.

The first usable slice has an attention list and run detail for a small set of representative fixtures: running, blocked with a proposed remedy, awaiting a decision, ready for PR review, failed, and uncertain. It displays the source and age of each observation and labels unavailable or stale data. An explicitly selected real run can be viewed after a safe adapter is implemented; a missing, malformed, changed or unsafe record must produce an honest unavailable state, not a crash or a fabricated success.

**Acceptance:**

- A reviewer can identify what needs attention and inspect the issue, run identity, worker summary, proposed remedy and available test/PR evidence without opening raw files.
- Fixture and adapter tests cover missing, malformed, oversized and symlinked records; secrets and raw transcripts do not appear in the interface or application logs. Validate bounded reads and canonical paths within configured run roots.
- With network and mutation actions disabled, navigating and refreshing the console makes no tracker, GitHub, worker or repository writes. Links and any optional refresh are clearly identified as external operations.
- Bind to local loopback by default; document browser exposure, local same-user limitations, origin/CSRF considerations and safe shutdown. Do not call localhost or a read-only UI an authentication or sandbox boundary.
- Verify the actual rendered interface at desktop and narrow widths, keyboard navigation, contrast, loading/empty/error states, and a real selected run with redacted evidence. Link screenshots or notes to the PR.

Exit: Austin can review the interface and real evidence safely; no approval controls appear operational. Decide from the evidence whether this read model fits before adding persistence or actions.

Current-phase work: [AS-78 wireframe](https://linear.app/austins-personal-workspace/issue/AS-78/wireframe-the-factory-operator-inbox-and-run-detail) → [AS-79 fixture console](https://linear.app/austins-personal-workspace/issue/AS-79/build-a-read-only-operator-console-with-fixtures) → [AS-80 selected-run adapter](https://linear.app/austins-personal-workspace/issue/AS-80/show-selected-factory-runs-in-the-read-only-console). AS-79 is blocked by the wireframe, and AS-80 by AS-79. There is no configured cycle.

### 2. Reliable run records and reconciliation

Introduce a durable controller-owned representation only after the read-only adapter reveals its needs. Specify run/attempt identities, event provenance, state transitions, crash recovery, claim scope, and how observed Linear/GitHub state is refreshed. Select storage based on demonstrated single-host requirements. Test interruption, restart, concurrent attempts and uncertain external outcomes. Preserve existing files and explain any migration and rollback.

Tracked at a high level by [AS-82](https://linear.app/austins-personal-workspace/issue/AS-82/design-durable-factory-run-state-and-reconciliation). AS-82 is implemented as [ADR 0012](decisions/0012-durable-run-state.md): a controller-owned `run-state.json` per run; multi-controller fencing and a database remain deferred.

### 3. Operator decisions and isolated execution

Prove an independently enforced boundary between the worker and the operator/controller before relying on approvals. Authenticate the operator and bind a short-lived decision to exact run, operation, resource, arguments and policy version. Deny by default; test worker self-approval, stale/changed input, replay, expiry, same-user bypass attempts and crash recovery. The UI calls controller operations rather than editing records itself. Do not enable privileged actions until the boundary is measured on the target host.

Tracked at a high level by [AS-81](https://linear.app/austins-personal-workspace/issue/AS-81/prove-an-operator-decision-and-worker-isolation-boundary); this can be investigated alongside run-state design after the read-only phase.

### 4. One brokered action and continuation

Choose one narrowly useful read for the assigned issue or matching PR, keep its credentials in the broker, and return only a typed minimal result. Demonstrate request, operator decision when required, execution, outcome and bounded worker continuation. Reconcile an uncertain result rather than blindly retrying. Integrate the continued result with reviewed commit and draft-PR gates, including a real end-to-end test. Do not enable arbitrary shell, broad filesystem/network access or automatic merge.

Tracked at a high level by [AS-83](https://linear.app/austins-personal-workspace/issue/AS-83/prove-one-brokered-action-through-worker-continuation), blocked on AS-81 and AS-82.

### 5. Rules and improvement loop

Add inspectable deterministic allow/deny/approval rules for demonstrated actions. Group recurring worker friction with impact, evidence and suggested remedies; Austin chooses whether to change tooling or propose a policy change. Only after a reliable audit trail exists, evaluate contextual judgments that may narrow access or escalate to a human. Measure whether changes reduce repeated blockers without weakening enforced boundaries.

The improvement-review portion is tracked at a high level by [AS-84](https://linear.app/austins-personal-workspace/issue/AS-84/review-recurring-worker-friction-and-proposed-improvements).

## Decisions and open questions

- **Fixed:** Elixir/OTP and Phoenix/LiveView are the intended initial stack; one selected issue and one worker remain the operating target. We will not use WorkOS Airlock.
- **Decided by the AS-78 wireframe (draft, pending Austin approval):** desktop two-pane versus narrow single-column layout, one reason line per list row with evidence and remedies in detail only, stage and freshness as separate labels, and read-only decision placeholders. See [the wireframe decisions](wireframes/AS-78-operator-console.md).
- **To prove before decisions:** which host isolation and operator authentication mechanism can protect the actual workflow, including local same-user and browser threats.
- **To decide after observing the read-only slice:** whether to adopt a database, which events need persistence, and which single external read is most useful to broker first.
- **Out of scope initially:** multiple personas, unattended merges, generic automation builders, multi-tenant administration, remote workers and permission changes driven automatically by worker suggestions.
