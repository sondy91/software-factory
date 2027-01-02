# Quest operator runbook

A quest records evidence for a selected factory run and its pinned outcome. The
operator supplies a JSON spec with `issue_id`, `criteria_revision`,
`required_criteria`, `policy_version`, `repository_id`, `pr_number`, `base_ref`,
`candidate_sha`, and `required_checks` (each with `workflow` and `job`). The
issue ID must match the selected run. Attach it, record each human criterion
acceptance and candidate review, and sync GitHub evidence:

```sh
factory quest AS-123 --spec PATH
factory quest AS-123 accept CRITERION --operator operator:austin
factory quest AS-123 review --operator operator:austin
factory quest AS-123 sync
```

Use an explicit non-empty human operator identity; identities beginning with
`worker:` or `worker-` are rejected. Acceptance is recorded as `factory_host` /
`human_operator` evidence. Sync reads checks, review and merge evidence through
the authenticated GitHub adapter, and refuses a PR head different from the
pinned candidate. Verification requires every criterion, required check, accepted
review and observed merge; a merge alone is insufficient. Repeated acceptances
and already recorded synced facts are duplicates, not new evidence.

## Reopen or revert

Reopen when an earlier outcome needs further work and should be assessed again.
Revert when the outcome should be withdrawn. An operator records the decision
against the selected run's attached quest:

```sh
factory quest AS-123 reopen --operator operator:austin
factory quest AS-123 revert --operator operator:austin
```

The same identity rules apply: the identity must be explicit and non-empty and
must not begin with `worker:` or `worker-`. Corrections are human-operator
evidence only, recorded as `factory_host` / `human_operator`; worker assertions
cannot correct an outcome. A correction supersedes earlier evidence in the
projection, while retaining the observations. A revert makes the quest
`withdrawn` with zero verified outcomes. A reopened quest is unverified until it
re-earns every requirement: each criterion, required check, accepted review and
observed merge must have qualifying evidence after the correction. Conflicts
also prevent verification. Repeating the same correction for the same criteria
revision is a duplicate.

The current recording flow deduplicates prior criterion and review acceptances,
and sync skips facts already recorded. Repeating those commands does not create
fresh evidence after a correction. Preserve the run and reconcile with the
operator if the required new evidence cannot be recorded; do not claim the
quest is verified based on the earlier evidence.
