# Local factory service

A per-user macOS LaunchAgent polls the [opt-in queue](AS-56-PREFLIGHT.md#automatic-pickup) at login and roughly once a minute while the Mac is awake. One poll can dispatch one issue. The worker's output still goes through the existing operator gates for committing, publishing a draft PR, and updating Linear.

```mermaid
flowchart LR
    LaunchAgent --> Supervisor
    Supervisor --> Main["Fetch origin/main"]
    Main --> Gates["Merged PR, CI, pinned Symphony, queue health"]
    Gates --> Release["Active release and previous release"]
    Release --> Worker["Queue run-once"]
    Worker --> Run["Persistent dispatch record and worker result"]
```

## Install

Use the existing [pinned and patched Symphony checkout](AS-56-PREFLIGHT.md#preparing-the-symphony-checkout), factory Git repository, authenticated GitHub CLI and SSH access, and dedicated Codex profile. The configured Linear key needs read and write access to team AS. A [Keychain write override](AS-56-PREFLIGHT.md#automatic-pickup) is available for separate credentials. The service uses mise (Erlang 28 and Elixir 1.19.5-otp-28), Node for the existing tracker adapter, and the local Codex CLI.

From the factory checkout, install the launcher and supervisor into a private directory:

```sh
service="$HOME/Library/Application Support/SoftwareFactory/service"
install -d -m 700 "$service" "$service/bin"
install -m 700 scripts/factory_service.sh "$service/bin/factory_service.sh"
install -m 600 scripts/factory_service.exs "$service/bin/factory_service.exs"
factory_service="$service/bin/factory_service.sh"
"$factory_service" pause
```

Write `service.json` under that directory, using absolute paths. Set its mode to `600`. The key file contains the Linear token. The configuration contains only its path.

```json
{
  "repo": "/Users/you/Projects/software-factory",
  "symphony": "/Users/you/Projects/software-factory-symphony",
  "key_file": "/Users/you/.software-factory/linear-key",
  "codex_home": "/Users/you/.software-factory/codex"
}
```

Prepare the newest eligible release without dispatching an issue:

```sh
"$factory_service" update
"$factory_service" status
```

For an update trial on a fresh installation, use `seed <full-sha>` first to install an older passing PR merge on the current main history. Then `update` stages and checks current `origin/main` without starting a worker.

Save the following as `~/Library/LaunchAgents/com.sondy91.software-factory.plist`. Substitute the installed absolute path for the launcher.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key>
    <string>com.sondy91.software-factory</string>
    <key>ProgramArguments</key>
    <array>
      <string>/Users/you/Library/Application Support/SoftwareFactory/service/bin/factory_service.sh</string>
      <string>tick</string>
    </array>
    <key>RunAtLoad</key>
    <true />
    <key>StartInterval</key>
    <integer>60</integer>
  </dict>
</plist>
```

Validate and load it while paused:

```sh
plist="$HOME/Library/LaunchAgents/com.sondy91.software-factory.plist"
plutil -lint "$plist"
launchctl bootstrap "gui/$(id -u)" "$plist"
"$factory_service" status
"$factory_service" resume
```

## Operate

- `status` shows the active and previous release, latest poll, last dispatched issue and any queue intent.
- `pause` prevents new scheduled polls from dispatching once they reach the queue gate. An existing worker can finish. `resume` enables future polls.
- `update` checks and promotes a release without picking up an issue. `rollback` validates the previous release and excludes the reverted SHA from future automatic promotion. A newer passing PR merge can advance the service again.
- A launchd restart reads the same state files. The service keeps release worktrees under `service/revisions/`, with dispatch records, run artifacts and issue claims in their existing private directories.
- A confirmed worker blocker records `blocked` and allows the next poll to consider another issue. An uncertain attempt retains the queue hold until [operator reconciliation](AS-56-PREFLIGHT.md#automatic-pickup).
- To unload the agent, pause pickup, wait for any in-flight worker to finish, then run `launchctl bootout "gui/$(id -u)" "$plist"`.

Promotion requires the exact latest main SHA to match a merged PR into main and a successful main-push Quality run. It also requires a clean detached checkout, its matching Symphony pin and patch, and a healthy read-only queue poll. The service retains the last active release when a candidate fails validation. A release requiring a different upstream pin or patch needs a matching operator-prepared Symphony checkout. Updating the stable launcher or supervisor itself requires reinstalling those two files.

The LaunchAgent runs under your macOS account. The existing workflow provides the Codex workspace sandbox and shell network policy. See the [evaluation runbook](AS-56-PREFLIGHT.md#preparing-the-symphony-checkout) for the worker's trust boundary.

### Operator command

Link the command once with `ln -sf "$PWD/scripts/factory" ~/.local/bin/factory`, then run `factory help`. It reads `service.json` and accepts identifiers such as `AS-123`.

- A failed run records its cause in a private `failure.json`. `factory show AS-123` and `factory logs AS-123` display it.
- When hosted Codex hits a usage limit before touching the workspace, the queue returns the issue to Todo and defers hosted dispatch until the reset time.
- `factory release` archives a hold after confirming that no process, claim, or lock remains. `factory retry AS-123` returns an unpublished issue to Todo for one more attempt.
- `factory publish AS-123` shows the diff, asks before committing and before pushing, and stores the evidence and approval hash in `publication.json`.
- Runs send macOS notifications, keep the Mac awake with `caffeinate`, and stage cached `node_modules` that are removed afterward.
- For idle polling, keep the Mac on AC power and run `sudo pmset -c sleep 0`.

### Verify the active release after a merge

After the service has had a chance to poll, run the installed launcher:

```sh
factory_service="$HOME/Library/Application Support/SoftwareFactory/service/bin/factory_service.sh"
"$factory_service" status
```

Compare `current.sha` in the JSON output with the full commit SHA on `main` for the latest reviewed PR merge. A match confirms the service is running that release. `current.sha` identifies the active release used for subsequent polls until the service promotes another release or rolls back.

`last_poll.update` reports the promotion result for the latest poll. Its `result` can be `promoted`, `unchanged`, `quarantined`, or `failed`. The field can be null if the poll skipped the update, for example while paused or held.

## Completed queue runs

After a merge, refresh the issue, owner, blockers, linked PR, review evidence and required checks under [the workflow gates](WORKFLOW.md). Reconcile In Review and Done as an operator. Confirm review of the published head and that the merge landed on the intended main branch. For a squash, obtain the original commits from the PR. A merge SHA alone cannot establish approval or publication.

From a trusted release with the service's Linear read credential in `LINEAR_API_KEY` and the GitHub CLI signed in, run `elixir scripts/factory_cleanup.exs`. This command reads Linear and GitHub directly. It requires a unique same-repository factory PR with the issue link, evidence, passing checks and no outstanding change requests. An exact GitHub approval before merge qualifies. Austin can also merge personally after an independent pass. This path verifies his GitHub account ID and login and requires the private controller ledger, delivered review receipts and current Linear description to match the issue, prepared base and final head. A manual comment alone cannot authorize cleanup. No tracker updates occur.

After upgrading the installed supervisor using the install steps above, service dispatch ticks also refresh `cleanup-preview.json` in the service directory. Service previews rotate one dispatch per tick with a separate cursor. The manual preview scans all dispatches. Both leave run data untouched. Review the path, recorded tip, decision and reason. The publisher records the initial commit in `commit.json`. Keep that receipt and the final `review-input.json` and `independent-review.json` together in the original run. For a repair series, both approval paths require the independent pass. Cleanup compares the entire ordered PR commit list against local parent links from the prepared base through the reviewed tip, including after a squash merge. Missing commits, rebases that replace the initial commit, merge commits and incomplete histories stay on hold. Only queue-owned clones or worktrees in the recorded run are eligible. Separate developer checkouts and service revisions stay outside this scope.

Unexpected ignored files, including dependency directories, hold the run for inspection. Review and relocate generated files before requesting a new preview. A retained local checkpoint or changed base branch also prevents clone deletion.

The supervisor defaults to preview only. Verify that the installed supervisor and selected release include cleanup support. After inspecting previews and explicitly authorizing recurring local deletion, set `"cleanup_after_merge": true` in the private `service.json`. Each dispatch tick then runs `--reconcile`, which advances a durable cursor one dispatch per tick, rechecks its exact plan and writes `cleanup-results.json`. Remove the setting to return to previews. Keep this disabled on shared or manually edited workspaces.

With explicit one-time local deletion approval, stop other writers and run `elixir scripts/factory_cleanup.exs --apply TOKEN` using the selected preview token. Keep the queue and claims directories private. The per-issue claim excludes another worker for this ticket, and process inspection is a snapshot. Neither prevents concurrent manual writes. The command rechecks eligibility, moves a standalone worker clone to `cleanup.clone` for final inspection or removes the exact registered scratch worktree and conditionally deletes its local ref. A stale registration must still identify the exact path, branch and tip. No global prune runs.

Retain scratch, checkpoints, dispatch records, saved reports and the cleanup journal under the existing run retention policy. Inspect `cleanup.jsonl`, `cleanup.pending` and `cleanup.done` after interruption. Reconcile a stranded cleanup claim and all processes before previewing again. A verified quarantine or remaining branch can receive a fresh token. Hold partial deletions, unexpected files and mismatched records for manual inspection.

The service stops cleanup descendants on timeout. A retained per-issue claim requires operator reconciliation before retrying that issue. Inspect the process tree, journal and workspace before releasing it. An uncertain automatic deletion leaves the service-level `cleanup-running` fence in place. Verify that cleanup and all descendants have stopped, inspect retained claims and journals, and archive the fence before resuming. Preview errors leave dispatch available. Private `cleanup-metadata-*` directories retain Git administrative backups. Cleanup retires original files and Git metadata under `cleanup-retired` by rename, preserving late writes. This removes active workspaces and registrations but retains disk usage until operator retention review. Reconcile interrupted renames before retry. Cleanup uses issue claims and never acquires the global queue lock.

## Unattended delivery

Set `"auto_deliver": true` in `service.json` to let the service commit, publish, review, and promote finished runs under [ADR 0007](decisions/0007-unattended-delivery.md). Reinstall the supervisor files first and install `gitleaks`. `factory show AS-123` reports progress or the reason a run parked.

## Local models

Map `model-*` labels to installed Ollama models in `~/.software-factory/models.json`. An issue without a model label uses hosted Codex.

```json
{
  "models": {
    "model-qwen": "qwen4:35b-a3b-nvfp4-155k",
    "model-muse": { "model": "muse-glimmer-1.5:30b-nvfp4-262k", "effort": "medium" }
  }
}
```

`factory models` shows what is available. An unknown or conflicting label, or an unavailable model, skips the issue without using its attempt. Each local run gets its own credential-free `CODEX_HOME`, up to 60 minutes, and a 20-minute stall timeout. To use a local reviewer for delivered runs, add `"reviewer": "<model>"` and run `factory models trial`.
