# ADR 0009: Grok adapter

Date: 2026-12-30

Status: accepted for supervised test runs. Implemented in `scripts/grok-worker.mjs`, `scripts/grok-session.mjs`, and `scripts/factory_models.exs`. Off until `models.json` selects Grok. Read [measured exposure](#measured-exposure) before enabling unattended delivery with Grok.

## Context

The factory ran only Codex. Grok 4.7 is available through a separate subscription, and Symphony speaks only the Codex app server protocol.

## Decisions

1. **Opt in per install.** `"default": "grok"` and `"reviewer": "grok"` in `~/.software-factory/models.json` select Grok. Without them the factory keeps Codex. The reserved labels `model-grok` and `model-codex` choose per issue. `run.json` records `harness` and `model`.
2. **Adapt behind Symphony.** `scripts/run-symphony-eval.sh` points `FACTORY_EVAL_CODEX_LAUNCHER` at `scripts/grok-worker.sh`. The adapter answers the four requests Symphony sends and runs one headless Grok turn. Claims, workspace setup, the worker prompt, cancellation, and the outcome record are unchanged, and so is the Symphony patch.
3. **Only a clean finish succeeds.** Symphony treats every `turn/completed` as success, so the adapter sends it only for exit 0 with `end_turn`. Everything else is `turn/failed`.
4. **Dedicated profile, fixed configuration.** Grok uses `~/.software-factory/grok` with one subscription login. Before each session the adapter rewrites that profile's configuration. MCP servers, account connectors, web search, subagents, workflows, memory, plugins, Claude and Cursor compatibility, telemetry, and updates are off. The environment is an allowlist and `HOME` is a private folder, `~/.software-factory/grok-home`. A workspace with its own `.grok` folder is refused.
5. **Verify the start.** The adapter stops the session if Grok reports another model, API-key auth, an MCP server, or an unexpected tool, or if Grok's own logs do not confirm the sandbox and that connectors are off.
6. **Narrow sandbox.** A custom profile extends `minimal`. Commands can write only in the workspace and a private temp folder, and can read system paths and the Node toolchain. `strict` was rejected because it exposes `~/Library`, where factory state lives.
7. **Edit through the shell.** The worker gets the shell, read, and search tools. Grok 2.0.31 refuses every file-tool edit when it cannot resolve `/tmp`, and granting `/tmp` would expose other programs' files and sockets. The adapter removes those tools and tells the worker to edit with shell commands.
8. **End every process.** On stop or timeout the adapter ends the whole process tree, including detached children, and confirms it is gone before reporting. If it cannot, the launcher keeps the controller lock.
9. **Keep native evidence.** `grok-settings.json`, `grok-events.jsonl`, and `grok-result.json` stay in the run folder, outside the sandbox. `factory logs` reads them.
10. **Check usage.** Grok starts only with a subscription login, complete usage data from `grok usage --json`, no pay-as-you-go spend, and usage below 80%. Otherwise [ADR 0008](0008-local-fallback.md) moves the work, or the work waits when no fallback is set. Grok has no distinct limit error, so the adapter reads usage every three minutes and after a failure. At 100% or any pay-as-you-go spend it stops and records `usage_limit_exceeded`. Two unreadable readings in a row also stop the run.
11. **Reconcile a Grok handoff.** A failed Grok turn leaves its claim. The queue archives it only when Symphony recorded a failed outcome for the same session, the adapter confirmed that session's processes ended, the claim belongs to that run, and nothing was published.
12. **Tool-less reviewer.** A review is a fresh Grok session in an empty folder with no tools. Grok rejects `--json-schema` on a subscription login, so the schema goes in the prompt and the host validates the reply strictly. Any tool call, error, malformed reply, or missing usage fails the review. The ledger records the harness. Grok needs its own passing trial.
13. **Screen for the Grok login.** Events, worker reports, files written during the run, and diffs are compared with slices of the Grok credentials. Delivery screening also protects the instruction files Grok reads, such as `CLAUDE.local.md`, `AGENTS.override.md`, `.lsp.json`, and `.cursorignore`. `.envrc` was already protected.
14. **No continuation.** The manual continuation path and Hex bundles are Codex-only and refuse Grok runs.

```mermaid
flowchart LR
    Queue["Queue picks Grok"] --> Usage{"Grok usage below 80%?"}
    Usage -->|no or unknown| Local["Local fallback"]
    Usage -->|yes| Symphony["Symphony"]
    Symphony -->|app server requests| Adapter["Grok adapter"]
    Adapter -->|headless turn| Grok["Sandboxed Grok session"]
    Grok -->|native events| Adapter
    Adapter -->|limit hit| Local
    Adapter -->|turn result| Symphony
    Symphony --> Deliver["Existing delivery gates"]
    Deliver --> Review["Tool-less Grok review"]
```

## Measured exposure

Measured on 2026-12-30 with Grok 2.0.31 on macOS 27.3.1, through the adapter in a disposable checkout. The probe recorded only whether each attempt worked.

| Attempt from a worker command                                                                            | Result       |
| -------------------------------------------------------------------------------------------------------- | ------------ |
| Read SSH keys, the Linear key, Codex, GitHub, and Docker credentials, personal `~/.grok`, `~/.gitconfig` | Blocked      |
| Read or list the home folder, `~/Library`, factory state, `/tmp`, `/var/folders`, `/Applications`        | Blocked      |
| Reach those through a symlink, a hard link, or `/System/Volumes/Data`                                    | Blocked      |
| Write outside the workspace and the private temp folder                                                  | Blocked      |
| Change the Grok login, configuration, sandbox profile, or hooks                                          | Blocked      |
| Keychain, ssh-agent, Docker socket, `ps`, `launchctl`, `osascript`, `defaults`, clipboard                | Blocked      |
| Account connectors and MCP servers                                                                       | None offered |
| `git`, `node`, `npm run qa` (83 tests)                                                                   | Worked       |
| Read the dedicated Grok login and Grok's session folders                                                 | **Allowed**  |
| Reach the internet while ignoring proxy settings, or a service on `localhost`                            | **Allowed**  |

Stopping a run ended background, orphaned, `nohup`, and detached children in under a second. Grok left no stray files or Git metadata in the workspace.

What this means:

- A worker command can read the factory's Grok login and send it anywhere. The deny rules on that file stop only literal paths. Credential screening catches plain copies in output and misses encoded ones.
- Grok's documentation says commands may still write some session data inside the Grok profile. The probe's writes there were refused.
- Commands can reach any local service that listens on TCP, such as Ollama.
- Grok has no per-run spending cap, and its CLI reports pay-as-you-go as `unlimited`. Spend can occur between usage checks. Keep auto top-up off on the account.
- Grok sends the issue and the workspace content to its provider.
- The Codex exposure in [ADR 0007](0007-unattended-delivery.md#worker-read-access) about commit subjects and screening limits applies here too.

## Live runs

Observed on 2026-12-30 with `grok-4.7` and `muse-glimmer-1.5:30b-nvfp4-262k` as the fallback.

- The Grok reviewer passed `factory models trial grok`.
- `factory check` routed to the fallback when `FACTORY_SIMULATE_EXHAUSTED` marked either Grok or Codex exhausted, and again during real limits on both.
- AS-153 ran on Grok through `factory run`. The turn took 76 seconds and 357,181 tokens, and every worker process ended. Grok refused its file-tool edits, so the worker wrote `docs/GLOSSARY.md` through the shell. `factory publish` opened [#63](https://github.com/sondy91/software-factory/pull/63). Grok had reached its cutoff by then, so the fallback reviewed it and passed it.
- AS-163 went through a candidate service with unattended delivery and Grok marked exhausted. The fallback built it and reviewed it, and [#64](https://github.com/sondy91/software-factory/pull/64) was marked ready. The issue's labels did not change.

Not yet observed live: a Grok ticket delivered end to end by the service, a Grok review of a real PR, and a limit hit during a run. Grok usage was past its cutoff until 2027-01-02. Tests with a fake `grok` cover the mid-run handoff. The reduced tool list and the editing note in decision 7 were added after AS-153 and checked only at session start.

## Alternatives

| Alternative                          | Reason not chosen                                            |
| ------------------------------------ | ------------------------------------------------------------ |
| Patch Symphony to drive Grok         | Changes the pinned patch and duplicates claims and outcomes. |
| Built-in `strict` sandbox            | Exposes `~/Library` and shared temp folders.                 |
| Grant `/tmp` so file-tool edits work | Exposes other programs' temp files and sockets.              |
| `--json-schema` for reviews          | Needs a paid API key, which is out of scope.                 |

## Consequences

- [ADR 0005](0005-harness-adapters.md) gains a second implemented harness. Local models stay behind Codex, so a Grok install with a fallback still needs Codex.
- The adapter depends on Grok's event format and log lines. A Grok update that changes them stops runs until the adapter is updated.
- Removing `"default"`, `"reviewer": "grok"`, `"grok"`, and any `grok` cutoff from `models.json` returns to Codex.
