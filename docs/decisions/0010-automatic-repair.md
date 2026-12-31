# ADR 0010: Automatic repair rounds

Date: 2026-12-30

Status: accepted. Implemented in `scripts/factory_repair.exs`, `scripts/factory_deliver.exs`, `scripts/repair-worker.mjs`, `scripts/review-loop.mjs`, and `scripts/review-followup.mjs`. Applies wherever [ADR 0007](0007-unattended-delivery.md) delivery runs.

## Context

ADR 0007 allowed one review. Any blocking finding parked the run, and optional findings stayed only in the review comment. The operator asked for a bounded repair loop that records whatever is left.

## Decisions

1. **Three review rounds.** Automatic delivery reviews a run at most three times, so at most two repairs happen. The review ledger, the delivery record, the commit record, and the publisher each enforce that cap. The same authorization covers a draft handed over through `factory publish`, whose prompt now names repair and follow-up.
2. **Stop on optional findings.** A pass ends the loop. Under the existing blocking rules that means no findings, or only low and advisory moderate ones. Any defect still blocks, whatever its severity.
3. **Recheck before repairing.** Before a repair worker starts, the controller confirms the unchanged base, the open draft at the reviewed head, green CI, and an unblocked `In Progress` issue with the same description.
4. **Same sandbox, separate clone.** `repair-worker.mjs` drives one turn through `codex-worker.sh` or `grok-worker.sh`, the launchers Symphony uses. The worker edits a clone under `<run>/repairs/<n>/work` while the controller holds the issue claim. The original workspace and report stay untouched until the fix passes screening. The prompt carries the criteria and the findings.
5. **Same model rules.** The repair uses the run's harness and model. A cloud harness past its cutoff moves to the [local fallback](0008-local-fallback.md). A run built locally is repaired locally. Without a worker the repair waits up to 24 hours.
6. **Screen, commit, push.** The controller screens the repair diff and the whole change since the base. For a draft published by hand it screens only the repair diff. It applies the screened diff to the original workspace, commits it without hooks, fast-forwards the same branch, and updates the PR body to name the new head. `commit.json` keeps the first commit and `repairs.json` lists the later ones.
7. **Full review again.** After CI passes, a fresh session of the recorded reviewer gets the full diff, the repair diff, and the previous findings. Carried findings keep their identity and cannot stop blocking. An omitted optional finding stays open, and an omitted blocker invalidates the report. A cloud reviewer out of usage between rounds may move once to the qualified local reviewer.
8. **One follow-up issue.** When findings remain at the end, the controller creates one issue in Backlog, assigned to the owner, with no labels and a `related` link to the original. It is low priority after a pass and high priority otherwise. A comment in the original review thread lists the findings and links the new issue.
9. **Promotion is unchanged.** A pass marks the PR ready and moves the issue to `In Review`, also after repairs. Blockers left at the end keep the draft and park the run. Merging stays manual.

```mermaid
flowchart LR
    Review["Review round"] -->|clean pass| Ready["Ready PR, In Review"]
    Review -->|pass with optional findings| Followup["Follow-up issue and comment"]
    Review -->|blockers, rounds left| Repair["Repair worker in a clone"]
    Review -->|blockers after round 3| Followup
    Repair -->|fix| Push["Screen, commit, push, CI"]
    Repair -->|no usable fix| Followup
    Repair -->|flagged or unsafe| Park["Park for operator"]
    Push -->|CI passed| Review
    Push -->|CI failed| Park
    Followup -->|passed| Ready
    Followup -->|blockers| Park
```

## Failure

- A repair worker that fails, times out, reports a blocker, leaves no usable report, changes nothing, or undoes the whole change ends the loop with a follow-up. A usage limit hit mid-repair is recorded as a deferral and ends the loop the same way.
- A hold that still lists blockers, including one caused by the token budget or an invalid later report, also ends with a follow-up.
- A flagged repair diff, an access request, unsafe Git metadata, a leaked Grok credential, failed CI, a moved base or head, a changed issue, and a review that produced no report park the run without a follow-up.
- If the controller cannot confirm that the repair worker stopped, it keeps the claim and the clone's controller lock.
- Each step is recorded before it starts and is never repeated. `followup.json` stores the IDs of the issue, relation, and comment before the first write. A failed follow-up parks the run, even after a pass.

## Evidence

Observed on 2026-12-30 against a throwaway local repository, with no PR or Linear writes.

- `grok-4.7` and local `qwen4:35b-a3b-nvfp4-155k` through Codex each fixed a seeded finding in a clone. The fix passed screening, was committed on top of the reviewed commit, and became valid review input. The claim was released.
- Hosted Codex was out of usage. The driver opened a session on the pinned model, reported the limit, recorded a deferral, and released the claim.
- Over three rounds on prepared diffs, the `grok-4.7` reviewer reported two blockers, resolved one and kept the other, then resolved the last and passed.
- The Linear mutations passed schema validation without being executed.

Tests with fake workers, reviewers, GitHub, and Linear cover the rest. Not yet observed live: a full repair loop on a real PR, a later round by a Codex or local reviewer, and the creation of a follow-up issue.

## Alternatives

| Alternative                       | Reason not chosen                                                                |
| --------------------------------- | -------------------------------------------------------------------------------- |
| Rerun Symphony for the repair     | Symphony claims only `Todo` issues and prepares a fresh workspace from the base. |
| Repair in the original workspace  | A failed attempt would disturb the published commit and the saved report.        |
| Review only the repair diff       | The controller reviewer must verify every criterion against the whole change.    |
| Label the follow-up `factory-run` | Leftover findings would start new work without the operator choosing it.         |
| Repair failed CI automatically    | The reviewer has no findings to give, and CI logs are a separate input to trust. |

## Consequences

- ADR 0007 no longer forbids repair rounds or more than one commit and review.
- The Linear writer key must be allowed to create issues.
- A repair runs inside the delivery tick, so new dispatch waits for it. Each tick runs at most one review or repair.
- A follow-up for a draft that still has blockers describes code that is not on `main` yet.
- Repair clones stay in the run folder. Cleanup does not remove them.
