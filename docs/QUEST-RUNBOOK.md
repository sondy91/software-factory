# Quest operator runbook

A quest records evidence for one selected factory run and its pinned PR candidate.
Before starting, identify the run, its Linear issue UUID, the GitHub repository
ID and PR, the candidate's full 40-character SHA, and the required criteria and
checks. The run must already exist. Use `factory runs` and `factory show AS-123`
to find and inspect it.

## Attach a spec

Create a JSON file such as `quest.json`, substituting the values for the run:

```json
{
  "issue_id": "11111111-1111-1111-1111-111111111111",
  "criteria_revision": "crit-v1",
  "required_criteria": ["first", "second"],
  "policy_version": "factory-outcome@1",
  "repository_id": "123456",
  "pr_number": 42,
  "base_ref": "main",
  "candidate_sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "required_checks": [{ "workflow": "Quality", "job": "Repository quality" }]
}
```

Use the issue UUID stored in the selected run, not its `AS-123` identifier.
Criterion IDs must be unique and non-empty; include at least one criterion and
one workflow/job check. The spec must contain only the fields shown. Attach it:

```sh
factory quest AS-123 --spec quest.json
```

The initial status is `unverified`. Reattaching the same outcome is safe; a
different outcome cannot replace the quest on that run.

## Record decisions and sync evidence

After personally checking each criterion and the candidate, record your
operator identity and decisions:

```sh
factory quest AS-123 accept first --operator operator:austin
factory quest AS-123 accept second --operator operator:austin
factory quest AS-123 review --operator operator:austin
factory quest AS-123 sync
```

Use your own explicit operator ID. Workers cannot accept criteria or reviews.
Repeated identical decisions are duplicates. The review command records an
operator's acceptance; sync can also record an approved GitHub review.

Sync uses the authenticated `gh` CLI to read the PR in the run's repository and
records available check, review, and merge observations in the local quest.
It is read-only on GitHub and Linear. It refuses a moved PR head instead of
repinning the candidate. Investigate a mismatch before proceeding; attaching a
different spec cannot replace the existing quest on that run.

Sync prints the quest status and missing requirements. A quest verifies only
when every required criterion, successful check, accepted review, and merge
observation is present, with no unresolved conflicts. For example, an open PR
cannot supply the merge observation. Sync again when new evidence is available.

## Correct an outcome

```sh
factory quest AS-123 reopen --operator operator:austin
factory quest AS-123 revert --operator operator:austin
```

Reopening makes the quest `unverified` and requires all evidence again after
the correction. Reverting withdraws the quest. These are operator decisions;
they do not change the PR or Linear issue. Repeating the same correction for
the same criteria revision is a duplicate.

The current CLI deduplicates decisions and synced facts against the entire
journal, including evidence from before a reopen. Repeating those commands may
therefore leave reopened requirements missing. Preserve the run and reconcile
with the operator before expecting it to verify again; do not edit the journal
by hand.
