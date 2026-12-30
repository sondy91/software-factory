# Independent review

A separate Codex or Grok session checks the committed diff against each acceptance criterion. A factory PR is marked ready, and its issue moves to In Review, only after a posted pass and green CI on the same commit.

## Run a review

Automatic delivery does this for you. Otherwise:

1. Run `factory publish AS-123` and approve the commit and the push.
2. Answer yes when asked to wait for CI and run independent review.
3. The command waits for CI, runs one review, and posts the result to Linear. On a pass it marks the PR ready.

The factory gives the reviewer the exact criteria, the changed files, the CI result, and the worker's report marked untrusted. The reviewer must verify every criterion and cite a changed file for each.

## Example

The issue for AS-200 says:

```md
Create docs/GLOSSARY.md.

## Acceptance criteria

- The glossary defines run and claim.
```

The worker adds that file, CI passes, and the reviewer posts:

```text
Reviewer · Round 1 · 3f2a9c1d4e5b · pass

The new glossary defines both required terms.

CI — Repository quality passed on 3f2a9c1d4e5b

Criterion 1 verified — docs/GLOSSARY.md — The list defines run as one worker attempt and claim as an exclusive lock.
```

The PR is then ready for you to merge.

## Read the verdict

| Verdict  | Meaning                                              | Next step                                                                                          |
| -------- | ---------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| `pass`   | Every criterion is verified and nothing blocks.      | Review and merge the PR.                                                                           |
| `repair` | A defect needs fixing.                               | Fix it on the PR branch and finish on GitHub, or run a [manual repair round](#run-a-manual-round). |
| `hold`   | The reviewer could not decide, or the review failed. | Read `factory show AS-123`.                                                                        |

Critical and high findings block. So does any defect, including an unmet criterion. Optional suggestions stay visible and do not block.

## Write criteria the reviewer accepts

- Use one `## Acceptance criteria` heading followed by 1 to 20 bullets.
- Indent continuation lines. Avoid nested lists.
- Describe things visible in the diff. The reviewer cannot run commands.
- Keep credential-like text such as `token:` out of the description.

## Choose the reviewer

Hosted Codex reviews by default. Set `"codex": { "reviewer": "gpt-6.2-sol" }` in `~/.software-factory/models.json` to choose its model. For [Grok](SETUP.md#8-use-grok-optional), set `"reviewer": "grok"` and run `factory models trial grok`. The Grok reviewer has no tools, and the factory rejects any reply that does not match the review schema. For a local model, set `"reviewer"` in `~/.software-factory/models.json` and run `factory models trial`. With a [local fallback](decisions/0008-local-fallback.md), that model reviews while cloud usage is exhausted, including once after a limit interrupts a review. See [setup](SETUP.md#7-add-local-models-optional).

## Run a manual round

Use this for repair rounds or when you want to supply measured evidence. Run it from a trusted checkout with `CODEX_HOME` and `LINEAR_API_KEY` set. `factory show AS-123` prints the run folder.

1. Keep the PR in draft. After a repair verdict, commit the fix in the run's workspace and push it to the same branch.
2. Write `review-input.json` in the run folder using the [manual format](REVIEW-REFERENCE.md). If the factory created the file, keep `base`, `builder`, `model`, and `criteria`, remove `controller`, and replace `head` and `evidence`.
3. Add an `answers` entry per blocker, such as `{"F1":{"target":"run.json","response":"Guarded dispatch.count against missing run.json","expected":"If run.json is absent the dispatch count is zero [dispatch.count=0]","dispute":false,"check":"node --test","result":"With run.json absent the dispatch count was zero [dispatch.count=0]"}}`.
4. Run `node scripts/review-loop.mjs run <run>` and read the preview. For a first round on a chosen Codex model, prefix the command with `FACTORY_REVIEWER_MODEL=<model>`. Later rounds keep the recorded model. If Grok reviewed the earlier round, confirm with `factory models` that Grok has usage left, because a manual round does not check it. Then prefix the command with `FACTORY_REVIEW_HARNESS=grok FACTORY_REVIEWER_MODEL=grok-4.7`. Then run `node scripts/review-loop.mjs post <run> <approval>`. Repeat from step 1 for another round.
5. After a pass on the original commit, run `elixir scripts/factory_run.exs sync-review --root <run>`. After a repair commit, mark the PR ready and move the issue yourself.

## Limits and recovery

A review stops after 8 rounds, 24 hours, or 400,000 tokens. One call gets 4 minutes, or 30 with a local reviewer. History lives in `independent-review.json`. Never delete it to clear findings. The [reference](REVIEW-REFERENCE.md#holds-and-recovery) covers continuing a stopped review and reconciling an interrupted one.
