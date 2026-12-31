# ADR 0004 — Factory outcome evidence

Date — 2026-11-24

Status — Proposed in [AS-108](https://linear.app/austins-personal-workspace/issue/AS-108/define-the-factory-outcome-and-evidence-contract)

## Context

The factory coordinates Linear, a macOS worker, GitHub publication, and CI through the existing Elixir and Symphony workflow. The [factory boundaries](0001-factory-boundaries.md) leave eligibility, approvals, and reconciliation with the controller and operator. Agent Guild needs a read model that can explain which outcomes were independently verified.

This ADR defines the contract for the first Software Factory feature outcome. [AS-82](https://linear.app/austins-personal-workspace/issue/AS-82/design-durable-factory-run-state-and-reconciliation) owns durable storage and recovery. [AS-109](https://linear.app/austins-personal-workspace/issue/AS-109/trace-one-linear-quest-through-verified-factory-evidence) implements the first trace against that boundary.

## Observed AS-104 trace

The identifiers below come from the saved dispatch and host run records, Linear state history, and authenticated GitHub reads. The table uses UTC on 2026-11-23. Local records are referenced by record name and run identifier.

| Step                   | Observed evidence                                                                                                                                                                                                                                            | Authority and limits                                                                                                                                                                                                                                                                  |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Issue and queue claim  | Linear issue `4d9b1c0c-4473-4a62-9105-afe0ae0020d4` was in Todo at 01:28:07.001. Dispatch `intent.json` identifies run `AS-104-31badf863df2657c` at 01:30:02.361975. Linear recorded In Progress at 01:30:08.213.                                            | The host records the local claim. [Linear state history](https://linear.app/austins-personal-workspace/issue/AS-104/document-how-to-verify-the-active-factory-release-after-a-merge) records the remote transition. Neither source supplies a versioned acceptance-criteria snapshot. |
| Worker and candidate   | `outcome.json` says `ready_for_review`. Host `run.json` records base `f3ee3958d8551fa45f3d0edbeaadbfd4bec0f8d7`. Host `commit.json` links the reviewed snapshot digest to candidate `1df9120b75a33230f86fd8bd9a03094fc9ca4bb0`.                              | Host records establish the exact candidate and handoff. The worker report supplies context. The review bundle contains worker output, with no structured human acceptance decision.                                                                                                   |
| Draft publication      | The publisher opened PR #30, created at 01:32:25, with the same candidate SHA and an AS-104 link. Linear recorded an attachment for that PR.                                                                                                                 | [GitHub PR](https://github.com/sondy91/software-factory/pull/30) establishes the repository, head, and base. The linked publication and host QA evidence establish the handoff.                                                                                                       |
| Required CI            | `Repository quality` succeeded at 01:34:58. Quality workflow run `45095133682` reports the exact candidate as its head SHA. Linear entered In Review at 01:35:09.278.                                                                                        | [GitHub CI](https://github.com/sondy91/software-factory/actions/runs/45095133682) proves the check for that head. Linear In Review records workflow state.                                                                                                                            |
| Human review and merge | GitHub returned zero review records and an empty review decision. GitHub recorded a merge by the repository operator into `main` at 01:36:30, producing squash commit `8a53079d0119b8fb4c2d8490d284d77b90f36e11`. Linear then recorded Done at 01:36:31.199. | The [GitHub merge record](https://github.com/sondy91/software-factory/pull/30) proves the merge and actor. Available records leave formal review and criterion-level human acceptance unknown.                                                                                        |

Linear briefly recorded In Progress again at 01:36:20.161 before Done. The source history gives no cause for the change. Preserve that observation as workflow history. A recovery projection must use authoritative merge and correction evidence to interpret the outcome.

Under the proposed contract, the AS-104 trace is **merged, with acceptance unverified**. The verified fixture below supplies the missing evidence using synthetic records.

## Decision

Use one canonical outcome per explicitly selected root Linear issue. For this slice its ID is `linear:<issue-uuid>`. The coordinator verifies project scope against the stable Linear project UUID. Link additional issues and PRs to the same outcome through an explicit operator-approved association. Record PR identity by GitHub repository ID and PR number, with its candidate SHA and intended base. A changed head replaces that PR’s evidence for the pending candidate. Surface conflicting outcome associations for operator reconciliation.

A new run receives an opaque `run_id` before dispatch. Each initial execution or continuation receives its own `attempt_id` under that run. Preserve the association across retries of observation or publication. For legacy records, the AS-82 migration can map the existing dispatch and run locator to an assigned ID once and retain that mapping. Worker identity, provider, model and session are separate attribution fields.

```mermaid
flowchart LR
    Linear["Linear issue and workflow history"] --> Observe["Authenticated observation adapters"]
    Host["Host run and operator decisions"] --> Observe
    GitHub["GitHub candidate, checks and merge"] --> Observe
    Observe --> Journal["Durable evidence and occurrence keys"]
    Journal --> Projection["Outcome verification state"]
    Projection --> Console["Read-only console"]
```

### Observation envelope

| Field                                | Meaning                                                                                                             |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| `schema_version`, `event_id`, `kind` | Versioned envelope and event kind. The first accepted append assigns the event ID.                                  |
| `source`, `occurrence_key`           | Authenticated adapter plus a stable upstream record identity and semantic revision.                                 |
| `outcome_id`, `run_id`, `attempt_id` | Canonical assignment and the factory execution that produced the candidate when applicable.                         |
| `occurred_at`, `recorded_at`         | Upstream occurrence time when available and local durable acceptance time.                                          |
| `candidate_sha`, `policy_version`    | Exact head covered by the evidence and versioned verification policy.                                               |
| `verifier`, `evidence`               | Authenticated adapter or operator with a stable principal reference, plus typed references to the source artifacts. |

The host maps events to their allowed evidence sources. A worker report is a source of commentary for the run. Authenticated GitHub reads, trusted host checks, and recorded human decisions supply verification evidence. Persist typed identifiers, state and provenance with redacted references. The console resolves only the evidence permitted by its existing access boundary.

### Completion and corrections

- Pin the acceptance-criteria revision and relevant candidate head. Version 1 requires a recorded decision by an authorized human for each required criterion, with supporting evidence. Record acceptance of the exact candidate through an authorized GitHub review or explicit operator decision. Publication authorization covers the draft push.
- Verify the required workflow and job results for that PR head and intended base. If a provider runs checks on a derived merge head, require an authoritative association with the exact candidate and base. Require the authoritative GitHub merge into the intended base and record its merge commit separately. When an outcome needs multiple PRs, the accepted criteria decision identifies the required PR heads and their merges.
- Surface missing, stale or conflicting facts as unverified, with the missing requirement and last trusted observation. Treat unknown schema or policy versions as unsupported evidence. Recheck mutable facts such as the current PR head or latest check result at the relevant gate. Preserve historical evidence for the commits it covered.
- Accept duplicate deliveries idempotently using `source` and `occurrence_key`. Compare normalized source facts, excluding delivery identifiers and local ingestion metadata. A conflicting fact for the same key needs reconciliation. Apply source-native revisions and explicit candidate references when observations arrive out of order. A later-arriving older fact cannot supersede its successor. An ambiguous order keeps the affected fact unverified.
- A verified reopen or revert appends a correction linked to the prior outcome and evidence. The projection can return the outcome to unverified or withdrawn while retaining history. A replaced verification can complete the same canonical outcome again as a state change. This projection counts one outcome, including when the work spans multiple PRs.

### Durability and replay

The observation and its unique occurrence key must commit before an acknowledgement or cursor advance. A retry after a crash must recover the previously accepted result for that key. If the read projection is asynchronous, its cursor advances only after the derived state is durable, or the projection rebuilds from the journal. Replaying accepted observations reconstructs the same verification state without requesting new runs, writing Linear or GitHub, or granting permissions.

AS-82 selects the storage mechanism and tests the crash points around persistence, acknowledgement, projection and reconciliation. The existing local files provide input to that work. Any uncertain external action is reconciled against the authoritative source before retry.

## Fixtures and scope

The [AS-104 replay snapshot](../fixtures/as-104-outcome-replay.json) records the
selected GitHub facts separately from the synthetic verified outcome. The
[offline replay tests](../../scripts/outcome-evidence.test.mjs) check the
candidate and merge as separate facts and preserve the unknown human decision.
This is not a host-journal export or the durable reducer in AS-109.

The [synthetic fixture set](../fixtures/factory-outcome-evidence.json) contains one verified outcome, the same outcome with a duplicate delivery, and a rejected worker self-report. The expected projection is explicit in each scenario. AS-109 implements these as reducer cases in [scripts/factory_quest.exs](../../scripts/factory_quest.exs), persisted through the durable run-state boundary; the [AS-109 trace](../evidence/AS-109-quest-trace.md) records that the real AS-104 outcome stays unverified for lack of a recorded human acceptance.

Keep the first projection tied to one explicit factory outcome. AS-110 owns persistent logical worker profiles, and AS-112 owns any accomplishment ledger and the policy for displaying corrections.
