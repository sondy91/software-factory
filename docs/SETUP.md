# Setup

One-time setup on a Mac. For daily use, see the [README](../README.md). The scripts are tied to one Linear project and one GitHub repository. To change that, see [retargeting](RETARGETING.md).

## 1. Install tools

You need Git, the GitHub CLI, Node.js 24 or later, [mise](https://mise.jdx.dev/), the Codex CLI, `pre-commit`, and `gitleaks`. The service finds tools only in `/opt/homebrew/bin`, `/usr/local/bin`, the system directories, and `~/.local/bin`.

```sh
gh auth login
git ls-remote git@github.com:sondy91/software-factory.git refs/heads/main
git config --global user.email
mise install erlang@28 elixir@1.19.5-otp-28
```

## 2. Clone the factory and Symphony

```sh
git clone git@github.com:sondy91/software-factory.git
cd software-factory
factory_repo="$PWD"
npm ci --ignore-scripts
pre-commit install
npm run qa

git clone https://github.com/openai/symphony.git ../software-factory-symphony
cd ../software-factory-symphony
git checkout be10a1b79df723d6d7612b5651c8522704dafb2e
git apply "$factory_repo/eval/symphony-single-issue.patch"
cd elixir
mise install
mise exec -- mix setup
mise exec -- mix test test/symphony_elixir/factory_evaluation_test.exs
cd "$factory_repo"
```

## 3. Add credentials

```sh
install -d -m 700 ~/.software-factory ~/.software-factory/codex
CODEX_HOME=~/.software-factory/codex codex login
install -m 600 /dev/null ~/.software-factory/linear-key
"${EDITOR:-vi}" ~/.software-factory/linear-key
```

The Linear key needs read and write access to team AS, including permission to create issues for [automatic repair](INDEPENDENT-REVIEW.md#automatic-repair). To use a separate writer key, store it in the login Keychain as `software-factory-linear-write` under your macOS username. Keep the dedicated Codex home free of other tools and credentials, and never put keys in the repository or an issue.

To choose the Codex models, add a `"codex"` block at the top level of `~/.software-factory/models.json`. Create the file if you have none:

```json
{
  "codex": { "model": "gpt-6.1-terra", "reviewer": "gpt-6.2-sol", "effort": "high" }
}
```

`"model"` implements issues, `"reviewer"` reviews them, and `"effort"` sets the worker's reasoning effort. All are optional. Without `"model"`, Codex picks its own default. Without `"reviewer"`, `gpt-6.3-astra` reviews. Effort is one of `none`, `minimal`, `low`, `medium`, `high`, or `xhigh`. Without an explicit `"effort"`, cloud effort follows the issue's Linear priority: Urgent and High use `high`, Medium uses `medium`, and Low and no priority use `low`. An explicit `"effort"` always wins over the priority mapping. The independent reviewer always uses `low` effort, regardless of priority or `"effort"`. Check the names with `CODEX_HOME=~/.software-factory/codex codex`, because a misspelled model fails only once work starts. These settings apply to issues the queue runs and reviews. Manual continuations use the Codex default, and a first manual review round needs `FACTORY_REVIEWER_MODEL=gpt-6.2-sol`.

## 4. Install the service

```sh
service="$HOME/Library/Application Support/SoftwareFactory/service"
install -d -m 700 "$service" "$service/bin"
install -m 700 scripts/factory_service.sh "$service/bin/factory_service.sh"
install -m 600 scripts/factory_service.exs "$service/bin/factory_service.exs"
"$service/bin/factory_service.sh" pause
```

Write `service.json` in that directory with absolute paths, then `chmod 600` it:

```json
{
  "repo": "/Users/you/Projects/software-factory",
  "symphony": "/Users/you/Projects/software-factory-symphony",
  "key_file": "/Users/you/.software-factory/linear-key",
  "codex_home": "/Users/you/.software-factory/codex"
}
```

Two optional settings, both off by default:

- `"auto_deliver": true` lets the service commit, open a draft PR, run independent review, repair findings for up to three rounds, file leftovers as a Backlog issue, and mark the PR ready. Read [ADR 0007](decisions/0007-unattended-delivery.md) and [ADR 0010](decisions/0010-automatic-repair.md) first, especially the remaining exposure.
- `"cleanup_after_merge": true` retires the workspace of merged runs. See [cleanup](FACTORY-SERVICE.md#clean-up-merged-runs).

Save this as `~/Library/LaunchAgents/com.sondy91.software-factory.plist` with your own path:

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

```sh
plist="$HOME/Library/LaunchAgents/com.sondy91.software-factory.plist"
plutil -lint "$plist"
"$service/bin/factory_service.sh" update
launchctl bootstrap "gui/$(id -u)" "$plist"
```

## 5. Link the command and start

```sh
mkdir -p ~/.local/bin
ln -sf "$PWD/scripts/factory" ~/.local/bin/factory
factory doctor
factory resume
```

`factory` uses the release the service is running. Set `FACTORY_HOME` to a checkout to use that one instead.

## 6. Keep the Mac awake

Runs hold off sleep with `caffeinate`. Idle polling stops when the Mac sleeps, so keep it on power and turn off sleep on AC:

```sh
sudo pmset -c sleep 0
```

## 7. Add local models (optional)

Install Ollama, pull the models, and create matching labels in Linear. Labels must start with `model-`. Then write `~/.software-factory/models.json`:

```json
{
  "models": {
    "model-qwen": "qwen4:35b-155k",
    "model-muse": { "model": "glimmer1.5:30b-128k", "effort": "xhigh" }
  },
  "fallback": "model-muse"
}
```

An entry can be a model name or an object with `model` and optional `effort` and `context`. Local models default to `xhigh` effort when no explicit `effort` is set, because local models cost wall-clock time rather than credits; an explicit `effort` wins. Without `context`, the factory reads `num_ctx` from the Ollama model. Ollama cloud models are refused. Check the result with `factory models`.

Hosted Codex reviews by default. To review locally, add `"reviewer": "<model>"` at the top level and run `factory models trial`. Reviews wait until that exact model passes. The trial checks that the model accepts one correct change and rejects one wrong change.

`"fallback"` is optional. It names the local model that takes over runs and reviews while cloud usage is exhausted ([ADR 0008](decisions/0008-local-fallback.md)). Run `factory models trial model-muse` once so it can review too. Codex switches at 90% used and Grok at 80%. To change that, add `"cutoffs": { "codex": 95 }`. To test the switch, run `FACTORY_SIMULATE_EXHAUSTED=codex factory check AS-123`.

Inference endpoints are loopback-only and prepared by the controller, never by a sandboxed worker ([ADR 0014](decisions/0014-inference-management.md)). Defaults are Ollama on port 11434 and MTPLX on port 8000. Override them with an `"inference"` block:

```json
{
  "inference": {
    "ollama": { "base_url": "http://127.0.0.1:11434", "load_timeout_ms": 120000 },
    "mtplx": { "base_url": "http://127.0.0.1:8000" }
  }
}
```

Check either backend read-only with `factory inference status`, confirm a loaded model with `factory inference check ollama <model>`, and prove a tool-capable session (cold start, reuse, release) with `factory inference verify mtplx <model>`. Verify reports the observed provider and model; a failed verify keeps checkpoints and any other owner's lease.

## 8. Use Grok (optional)

Read the [measured exposure](decisions/0009-grok-adapter.md#measured-exposure) first. Keep the Codex setup from step 3, because local models and the fallback run through Codex. Turn off auto top-up on your Grok account. Then install the Grok CLI in `~/.local/bin` and sign in to a dedicated profile:

```sh
install -d -m 700 ~/.software-factory/grok
GROK_HOME=~/.software-factory/grok grok login
```

Add this key at the top level of `~/.software-factory/models.json`:

```json
{
  "grok": { "model": "grok-4.7" }
}
```

- Codex stays the default. Create the `model-grok` label in Linear and add it to an issue to run that issue on Grok.
- To make Grok the default, add `"default": "grok"`. A `model-codex` label then sends one issue to Codex.
- To review with Grok, add `"reviewer": "grok"` and run `factory models trial grok` once.
- `"grok"` also takes `effort`, `max_turns` (default 100), and `timeout` in seconds (default 1200). Without an explicit `effort`, Grok follows the same priority mapping as hosted Codex: Urgent and High use `high`, Medium uses `medium`, and Low and no priority use `low`. An explicit `effort` wins.

Run `factory doctor`. Grok work moves to the fallback, or waits, at 80% used. Change that with `"cutoffs": { "grok": 70 }`. The factory rewrites the profile's configuration before every session, so do not edit it. To remove Grok, delete those keys and any `grok` cutoff.

## Worker boundary

A Codex worker runs as your macOS user inside a Codex sandbox. It can write to its workspace, has no network, and cannot read most of your home directory. Its environment excludes the Linear key. [ADR 0007](decisions/0007-unattended-delivery.md#worker-read-access) lists what remains exposed. To test the sandbox, run this from a scratch checkout:

```sh
CODEX_HOME=~/.software-factory/codex node /path/to/software-factory/scripts/codex-sandbox.mjs --probe "$(command -v codex)" ls ~/.ssh
```

A Grok worker runs inside a Grok sandbox. It can write only to its workspace and a private temp folder, and cannot read your other credentials. It can read its own Grok login and reach the network. [ADR 0009](decisions/0009-grok-adapter.md#measured-exposure) has the measurements.

Container dispatch is disabled. See the [containment evidence](evidence/AS-136-container-containment.md).
