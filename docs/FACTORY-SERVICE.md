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
  "key_file": "/Users/you/.software-factory-eval/linear-key",
  "codex_home": "/Users/you/.software-factory-eval/codex"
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

### Verify the active release after a merge

After the service has had a chance to poll, run the installed launcher:

```sh
factory_service="$HOME/Library/Application Support/SoftwareFactory/service/bin/factory_service.sh"
"$factory_service" status
```

Compare `current.sha` in the JSON output with the full commit SHA on `main` for the latest reviewed PR merge. A match confirms the service is running that release. `current.sha` identifies the active release used for subsequent polls until the service promotes another release or rolls back.

`last_poll.update` reports the promotion result for the latest poll. Its `result` can be `promoted`, `unchanged`, `quarantined`, or `failed`. The field can be null if the poll skipped the update, for example while paused or held.
