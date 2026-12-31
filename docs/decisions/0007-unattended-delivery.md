# ADR 0007: Unattended delivery

Status: accepted. Implemented in `scripts/factory_deliver.exs`. Off by default.

## Decision

Setting `"auto_deliver": true` in the private `service.json` is the operator's standing authorization for the controller to deliver finished queue runs without a per-run approval. Only the JSON boolean `true` enables it. Removing it stops delivery at the next service tick. Runs that finished before it was enabled stay manual.

Under that authorization the controller may, for one run on `sondy91/software-factory` targeting `main`:

1. Create one commit from the screened worker diff.
2. Push that commit to the run's `factory-eval/<issue-id>` branch and open a draft PR.
3. Run up to three independent reviews and post each result to the Linear issue.
4. Between reviews, start a repair worker, commit its screened fix, and push it to the same draft, as [ADR 0010](0010-automatic-repair.md) describes.
5. Create one follow-up issue for remaining findings and comment on the original issue.
6. Mark the PR ready and move the issue to `In Review`.

The controller never merges, closes issues, or force-pushes. The worker gains no new authority: it still cannot commit, push, or write to Linear. [ADR 0006](0006-worker-draft-publication.md) remains proposed.

```mermaid
flowchart LR
    Ticket["Linear issue with factory-run"] --> Worker["Codex or Grok worker"]
    Worker --> Screen["Screen diff"]
    Screen -->|flagged| Manual["Park for operator"]
    Screen -->|clean| Draft["Commit and push to draft PR"]
    Draft --> CI["GitHub CI"]
    CI -->|fail| Manual
    CI -->|pass| Review["Independent review"]
    Review -->|pass| Ready["Ready PR, In Review"]
    Review -->|repair, rounds left| Repair["Repair worker"]
    Repair --> Screen
    Review -->|blockers left or hold| Manual
```

## Gates

- **Admission.** Preflight rejects issues whose acceptance criteria the reviewer cannot parse. Dispatch stops while three factory PRs are open or about to open.
- **Screening.** The repository is public, so the controller screens the diff first. It runs `gitleaks` with the trusted `eval/delivery-gitleaks.toml`, applies the reviewer's sensitive-diff check, and compares against the factory's own credentials, including the Grok login. Binary files, symlinks, mode changes, and diffs over 256 KB, 20 files, or 2,000 lines are held back.
- **Protected paths.** Changes to CI, hooks, dependencies, agent instructions (including those Grok reads), `eval/`, quality gate configuration, and the gate-deciding scripts (screen, review, preflight, claim, delivery, repair, publish, commit, service) wait for manual publishing. Feature scripts under `scripts/` (CLI, queue, run, new modules and their tests) are guarded by independent review, CI and the repair loop instead: banning all of `scripts/` parked nearly every run, since the factory itself lives there.
- **No host execution.** The automatic commit runs no candidate code, Git hook, or signing program. GitHub CI, which has a read-only token and no Actions secrets, runs the tests.
- **Review.** The controller supplies the exact criteria, the changed files, the CI result for that head, and the worker report marked untrusted. The reviewer runs in a separate session, must verify every criterion, and must cite a changed file for each. The existing SHA binding, blocking rules, budgets, and posted receipts apply.
- **Repair.** [ADR 0010](0010-automatic-repair.md) covers later rounds, repair workers, and the follow-up issue.
- **Promotion.** Promotion needs a posted pass and green CI on the same base and head.

## Failure

Each service tick advances a run by one step and records progress in `delivery.json`. A flagged diff, failed or stalled CI, a moved base or head, blockers left when the repair loop ends, a hold verdict, or an interrupted or uncertain write parks that run and notifies the operator. Other runs continue. Writes are recorded before they start and are never repeated automatically. A repair is a new attempt on a new commit and repeats no earlier write. The one repeated step is a review: with a [local fallback](0008-local-fallback.md), a cloud review cut off by a confirmed usage limit before any verdict runs once more on the qualified local reviewer.

## Worker read access

This section covers Codex workers. [ADR 0009](0009-grok-adapter.md#measured-exposure) covers Grok workers, which can read their own Grok login and reach the network. Read it before combining Grok with unattended delivery.

The default Codex `workspace-write` sandbox lets the worker read the whole home directory, including SSH keys and the factory's Linear key. `scripts/codex-sandbox.mjs` replaces that sandbox with a Codex permission profile. The profile denies every entry in the home directory except the workspace and a few toolchain directories, always denies common credential paths and `CODEX_HOME`, and keeps the network off. The relay keeps that list out of the model prompt, refuses escalation requests, and stops if Codex does not confirm the profile.

Remaining exposure:

- Toolchain directories (`~/.local/bin`, `~/.local/share/mise`, `~/.mix`, `~/.hex`, `~/.codex/packages`) and `~/.gitconfig` stay readable.
- Files outside the home directory, including shared temporary directories and mounted volumes, stay readable.
- Entries created in the home directory after a run starts are readable.
- Codex itself runs outside the sandbox and sends the issue description to the model provider.
- The commit subject is derived from the Linear issue title.
- Scanners miss some secrets and most private prose. A worker can still publish the content of a Linear issue through its diff.
