# Factory service

A LaunchAgent checks Linear about once a minute and runs one issue at a time. Install it with [setup](SETUP.md).

```mermaid
flowchart LR
    LaunchAgent --> Supervisor
    Supervisor --> Main["Fetch origin/main"]
    Main --> Gates["Merged PR, CI, pinned Symphony, queue health"]
    Gates --> Release["Active release and previous release"]
    Release --> Worker["Queue run-once"]
    Worker --> Run["Persistent dispatch record and worker result"]
```

## Example: ship a small docs change

1. Create AS-200 in Linear, assigned to you, in Todo, with the `factory-run` label and a bulleted `## Acceptance criteria` section.
2. Run `factory check AS-200`. It answers `Ready to run on hosted Codex.` or names the harness you configured.
3. Wait a minute, or run `factory run AS-200`.
4. With automatic delivery on, `factory runs` shows `delivering (waiting for CI)` and then `in review`. A notification shows the PR address.
5. Merge the PR on GitHub. On a later poll the service adopts the new `main`.

## Operate

| Task                                        | Command                           |
| ------------------------------------------- | --------------------------------- |
| See the current state                       | `factory status`                  |
| Confirm the executing and service revisions | `factory --version`               |
| Find setup problems                         | `factory doctor`                  |
| Stop or start pickup                        | `factory pause`, `factory resume` |
| Clear a held queue                          | `factory release`                 |
| Try an unpublished issue again              | `factory retry AS-123`            |
| Adopt or re-publish an interrupted run      | `factory adopt AS-123`            |
| Publish or continue delivery by hand        | `factory publish AS-123`          |
| List models and cloud usage                 | `factory models`                  |

`factory` shows each issue's title beside its identifier. `factory doctor` marks exhausted or unknown cloud usage as `WARN` and shows the share left. Warnings do not fail the command.

`factory publish` shows the reviewed diff, then runs `npm run qa` without `FACTORY_AUTO_DELIVER`, the Linear key, or the factory Codex home. A passing check prints one result line. A failing check prints the failing tests and does not create the commit.

## Reconciling interrupted runs

`factory resume` only unpauses automatic pickup, which dispatches Todo
issues. It then prints a report-only reconciliation sweep over factory-owned
runs (`queue/dispatches/<uuid>`, `queue/runs/<run>/work`, recorded
`run.json` and `base_sha`). The sweep classifies each run as `adopt`,
`republish`, `requeue`, `parked`, `retireable`, or `needs_decision` and
starts no worker. `factory status` and `factory queue` show the same
unreconciled entries, including In Progress issues.

`factory adopt AS-123` handles one run explicitly. Adoption requires the
issue to still be In Progress, Austin-owned, labelled `factory-run`, and
unblocked, with no live claim, active dispatch, `.controller-lock`, or busy
processes. It re-acquires the exclusive claim before any mutation, stays
In Progress (no Todo bounce), writes `checkpoint.json` in the preserved
workspace, and starts a new worker there with model, usage, and fallback
routing identical to a fresh dispatch. A run with an open or merged PR, or
with `commit.json`, `delivery.json`, or `continuation.json`, is not adopted
as new work: a recorded commit or surviving `factory-eval/<uuid>` branch is
re-published from existing evidence without a fresh worker, otherwise the
run is parked. A dirty tree against a moved `main` base is parked or
requeued fresh-clean; the sweep never auto-rebases it.

`factory release` refuses while any process from the run is alive. If it reports a leftover claim, confirm the worker is gone and run `factory release --stale-claim`.

## Turn on automatic delivery

1. Read [ADR 0007](decisions/0007-unattended-delivery.md) and [ADR 0010](decisions/0010-automatic-repair.md) and install `gitleaks`. If you use Grok, also read its [measured exposure](decisions/0009-grok-adapter.md#measured-exposure).
2. [Reinstall the supervisor](#reinstall-the-supervisor).
3. Add `"auto_deliver": true` to `service.json`.
4. Run `factory doctor`.

Only runs that start afterward are delivered automatically. Remove the setting to stop at the next poll.

Delivery commits, opens a draft PR, waits for CI, and reviews. After a `repair` verdict it [repairs and reviews again](INDEPENDENT-REVIEW.md#automatic-repair), up to three rounds in all. `factory runs` then shows `delivering (repairing)` and `delivering (waiting for CI, round 2 of 3)`. Remaining findings go to a follow-up issue in Backlog, which `factory show AS-123` links. The Linear key must be allowed to create issues. New work waits while a review or repair runs.

### Clear a stuck repair

If `factory show AS-123` says to confirm the repair worker stopped, the run keeps its claim.

1. Check that no process uses the run folder: `lsof +D "<run>/repairs"`.
2. From a trusted checkout, run `bash scripts/factory_claim.sh reconcile <issue-id> --confirmed-stopped-and-reviewed "<what you checked>"`. The issue ID is `issue_id` in `<run>/run.json`.
3. Remove the empty `<run>/repairs/<n>/work/.controller-lock` folder. Finish or close the PR on GitHub.

If delivery parked while filing a follow-up, `<run>/followup.json` holds the IDs to look up in Linear.

## How pickup works

- Issues run by priority, then age. Each issue gets one attempt unless you retry it.
- Hosted Codex runs get 15 minutes and Grok runs 20. Local runs get 60 minutes and a 20-minute stall timeout.
- Without a fallback, if hosted Codex hits its usage limit before changing anything, the issue returns to Todo and hosted pickup waits for the reset. Grok work waits whenever Grok usage is exhausted or unknown.
- With a [local fallback](decisions/0008-local-fallback.md), cloud work runs on that model while usage is exhausted or unknown. If a limit interrupts a run, the partial attempt stays in its folder and the issue restarts once on the fallback. `factory show AS-123` gives the reason.
- Any other failure holds the queue and records the cause in `failure.json`.
- An issue with an unknown or conflicting `model-` label, or a local model Ollama lacks, waits without using its attempt. The factory never substitutes another model for a local one.
- Workers get cached `node_modules`, which are removed after the run.

## Update or roll back

The service adopts a new `main` commit on its own once that commit comes from a merged PR, passes CI, matches the Symphony pin and patch, and passes a queue health check. Otherwise it keeps the current release.

```sh
svc="$HOME/Library/Application Support/SoftwareFactory/service/bin/factory_service.sh"
"$svc" status     # current.sha is the active release
"$svc" update     # adopt main now without starting work
"$svc" rollback   # return to the previous release and skip this one
```

## Reinstall the supervisor

The supervisor does not update itself. After a change to `scripts/factory_service.*` merges:

```sh
service="$HOME/Library/Application Support/SoftwareFactory/service"
install -m 700 scripts/factory_service.sh "$service/bin/factory_service.sh"
install -m 600 scripts/factory_service.exs "$service/bin/factory_service.exs"
```

## Clean up merged runs

By default the service only previews cleanup in `cleanup-preview.json`.

1. From a trusted checkout with `LINEAR_API_KEY` set, run `elixir scripts/factory_cleanup.exs`.
2. To retire one workspace, run `elixir scripts/factory_cleanup.exs --apply <token>` with the token from the preview.
3. To do this automatically, add `"cleanup_after_merge": true` to `service.json`.

Cleanup retires files inside the run folder and leaves repair clones in place, so disk use stays until you delete old runs. If the service reports `Reconcile interrupted cleanup`, see the [cleanup reference](CLEANUP-REFERENCE.md).

## Where things live

Everything is under `~/Library/Application Support/SoftwareFactory/`. Keep it private.

- `service/` holds settings, status, and releases.
- `queue/runs/` holds one folder per run. `queue/dispatches/` records attempts.
- `queue-reconciled/` and `queue/retired/` hold released holds and retried attempts.
- `queue/deferral*.json` and `queue/handoffs/` track usage limits. `reviewer-trials/` holds passed reviewer trials.
- Automatic repair adds `repairs.json`, one `repairs/<n>/` folder per attempt, and `followup.json` to a run folder.
- A Grok run adds `grok-settings.json`, `grok-events.jsonl`, and `grok-result.json` to its folder.

## Uninstall

Run `factory pause`, wait for any run to finish, then `launchctl bootout "gui/$(id -u)/com.sondy91.software-factory"`.
