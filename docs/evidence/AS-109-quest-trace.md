# AS-109 quest trace: one real issue through verified factory evidence

## Result

The quest reducer in [scripts/factory_quest.exs](../../scripts/factory_quest.exs)
persists accepted observations in the durable `run-state.json` boundary
([scripts/factory_run_state.exs](../../scripts/factory_run_state.exs)).
Replaying a journal after reload reconstructs the same quest state, and
duplicate deliveries keyed by `source` + `occurrence_key` have one effect.

The real historical trace, AS-104, stays **unverified**. That is the
correct outcome: GitHub recorded the merge, but no human acceptance
decision was recorded, so the reducer must not verify it. The synthetic
fixture in
[docs/fixtures/factory-outcome-evidence.json](../fixtures/factory-outcome-evidence.json)
shows the same reducer reaching `verified` only when criterion
acceptance, an exact-candidate check, accepted review, and merge are
all present.

## Real AS-104 trace (from ADR 0004)

| Step         | Evidence                                                                                                                            | Quest effect                                                    |
| ------------ | ----------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| Queue claim  | Linear issue `4d9b1c0c-4473-4a62-9105-afe0ae0020d4`; run `AS-104-31badf863df2657c`; base `f3ee3958d8551fa45f3d0edbeaadbfd4bec0f8d7` | Canonical outcome `linear:4d9b1c0c-4473-4a62-9105-afe0ae0020d4` |
| Candidate    | PR #30, head `1df9120b75a33230f86fd8bd9a03094fc9ca4bb0`                                                                             | Exact candidate pinned                                          |
| Required CI  | `Repository quality` succeeded for that head (run `45095133682`)                                                                    | `check.completed` accepted                                      |
| Human review | GitHub returned zero review records; no recorded acceptance decision                                                                | `review.accepted` missing                                       |
| Merge        | Squash merge `8a53079d0119b8fb4c2d8490d284d77b90f36e11` into `main`                                                                 | `merge.observed` accepted                                       |

Missing: `review.accepted` and the per-criterion human decisions, so
the quest remains `unverified` with `verified_outcome_count` 0. The
merge alone never promotes it. No Linear or GitHub state was changed
for this evaluation; the host operator owns publication and approval.

## Covered cases

- Stale check on a different commit: rejected, check stays missing.
- Green check without accepted criteria: unverified, criterion missing.
- Duplicate or out-of-order observations: one effect, still verified.
- Missing review: unverified with `review.accepted` missing.
- Conflicting redelivery for the same occurrence key: held as a
  conflict, quest unverified until reconciled.
- Worker self-report claiming review: rejected; only authenticated
  GitHub reads and recorded human decisions verify.

Run with `elixir scripts/factory_quest_test.exs` and `npm run qa:elixir`.
