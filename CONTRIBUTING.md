# Contributing

## Workflow

1. Read [the plan](docs/PLAN.md), [architecture](docs/ARCHITECTURE.md), and applicable decision records.
2. Use a Linear issue assigned to Austin Sonderman (`5d1cde63-c19f-4de7-b168-031ea547bee4`) with observable acceptance criteria and a priority. Apply the [workflow gates](docs/WORKFLOW.md). Assign a cycle when one exists; do not invent cycle IDs or silently change team settings.
3. Create the branch using the issue's `gitBranchName`. Use an isolated Git worktree for each concurrent agent working in this repository.
4. Implement only the current approved phase. Update README, CONTRIBUTING, AGENTS, and decisions when behavior or scope changes.
5. Run the checks appropriate to the change and record the evidence. Runtime assertions require actual execution; simulated results must be labeled.
6. Make atomic conventional commits: `<type>: <description>`. Allowed types: feat, fix, chore, docs, style, refactor, perf, test.
7. Get explicit confirmation before pushing, force-pushing, or destructive Git operations. The only standing push authorization is opt-in unattended delivery under [ADR 0007](docs/decisions/0007-unattended-delivery.md). GitHub is the primary remote; any GitLab mirror is configured later.
8. Open a GitHub PR linked to the issue after publication is authorized. Required CI and review must pass before merge. Leave the issue open until the work has passed the applicable review/merge gate.

To hand an issue to the factory instead, follow the [daily guide](README.md).

## Development setup and quality checks

Node.js 24+, pre-commit 4.7.0, and Go (used to build pinned Gitleaks/actionlint hooks) support repository quality. The controller also runs its preflight, screening, sandbox, and review scripts on Node. No JavaScript application is introduced. Install pre-commit with your package manager, for example `brew install pre-commit` on this Mac, then:

```sh
npm ci --ignore-scripts
pre-commit install
npm run qa
pre-commit run --all-files
pre-commit run gitleaks-history --hook-stage manual --all-files
```

The standalone controller scripts use Elixir **1.19.5**
(compiled for OTP 28) and Erlang/OTP **28.5**. Install those versions locally, then
run the same command as the GitHub `Repository quality` job:

```sh
npm run qa:elixir
```

This checks all `scripts/*.exs` with `mix format --check-formatted`, loads all
`*_test.exs` suites and their implementations with compiler diagnostics, fails on
warnings, and runs ExUnit. No Mix project, Hex, or Rebar installation is needed.
It is separate from `npm run qa` and pre-commit; run both quality commands locally.
CI provisions exact versions with the SHA-pinned setup-beam action on Ubuntu 24.04,
then runs the standalone and [console checks](console/README.md#checks) on every PR and push to main.

The tests use temporary local Git repositories, mocked command runners, and fake
GitHub/Codex/Grok CLIs. Continuation tests launch a real local child process with a
fixed fake harness; they do not call a model or prove OS sandbox isolation. The
runner restricts Git to file transport, ignores global/system Git configuration, and sets npm offline mode. Tests require Git and npm but no service
credentials or network access; tool installation in CI requires network access.
To verify failure propagation, temporarily add `test "fails", do: assert(false)`
inside a test module and run `npm run qa:elixir`: it must exit nonzero. Restore the
fixture before publication. The CI step has no failure suppression, so that exit
fails `Repository quality`.

`pre-commit install` installs this clone's commit hook; a Git clone alone does not activate hooks. The local hook and the GitHub `Repository quality` job share the applicable checks below. CI runs the manual stage, adding the history scan and excluding the local-only branch guard:

| Check                     | Purpose                                                                                                                                                                                    |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Prettier                  | Consistent Markdown, JSON/YAML, and development-script formatting                                                                                                                          |
| markdownlint-cli2         | Markdown structure and local heading-link syntax                                                                                                                                           |
| Documentation checker     | Relative link targets, Mermaid syntax, and equality of embedded/standalone diagrams                                                                                                        |
| Checker regression tests  | Broken links, repository escapes, diagram drift, invalid syntax, and valid fixtures                                                                                                        |
| Gitleaks                  | Staged secret detection locally; reachable-history scan in CI, with findings redacted                                                                                                      |
| actionlint                | GitHub Actions schema, expressions, action inputs, and workflow semantics                                                                                                                  |
| Standard pre-commit hooks | Whitespace/EOF, YAML/JSON syntax, conflict markers, case conflicts, symlinks, executable/shebang consistency, direct main/master commits, private-key patterns, and oversized staged files |

Use `npm run format` to apply formatting, inspect the diff, and stage the intended files again. Checks fail rather than silently skipping missing dependencies. `npm ci --ignore-scripts` installs from the committed lockfile. Dependencies and actions are pinned; update them deliberately and rerun the checks. Temporary transitive overrides pin `re2js` and the Markdown math parser's `katex` to patched versions; reassess them when updating markdownlint.

Gitleaks uses pinned upstream default rules with no blanket allowlist or ignored baseline. The commit hook inspects staged changes; `--all-files` does not turn that into a history scan. CI checks out full reachable history and runs the separate manual `gitleaks-history` hook. Run it locally before publication too. Findings are redacted; do not paste raw tokens into issues. A confirmed leaked credential must be revoked/rotated; a later deletion does not remove it from Git history. Review specific false positives rather than disabling the scanner.

The `no-commit-to-branch` hook blocks local commits on `main`/`master`; it does not replace server-side branch rules. actionlint may use a system ShellCheck if available. Extend the standalone Elixir checks for new runtime code. Add a pinned ShellCheck check for the shell scripts and Go formatting/vet/tests when Go code exists. Dependency advisory checks can run separately in CI or dependency-update tooling; avoid network-dependent audits on every commit.

The checker uses real Markdown tokens, ignores links inside code examples, and checks local path targets. It does not fetch external URLs or prove cross-file anchor correctness. Mermaid parsing checks syntax, not visual layout. The `.mmd` files in [docs/diagrams](docs/diagrams) must match embedded blocks in the documents.

Local hooks are bypassable; CI supplies a remote check. This repository is public. Mark `Repository quality` required through GitHub branch rules before considering unattended merges. No branch-protection configuration or runtime enforcement is claimed by adding a workflow file. Human review remains required by project policy.

Cover new Elixir behavior with ExUnit tests in `scripts/*_test.exs`. When Go code arrives, add `gofmt`, `go vet`, and meaningful Go tests. Do not scaffold empty language projects solely to make those commands pass.

## Evidence and boundaries

Each runtime phase should record the exact revision and tool versions, commands, expected/observed results, failure behavior, resource measurements, and a conclusion against its exit gate. Store sanitized reports in `docs/evidence/`. Keep raw logs, workspaces, artifacts, and credentials outside version control.

Planning authorization does not authorize provisioning, paid services, real autonomous runs, or unattended repository writes. Runs preserve the user's push-confirmation rule unless a specific run is explicitly authorized in advance or the operator enabled unattended delivery under [ADR 0007](docs/decisions/0007-unattended-delivery.md). Changes to the worker sandbox, delivery screening, or review gates must update that ADR. Changes to automatic repair must update [ADR 0010](docs/decisions/0010-automatic-repair.md). A new cloud harness needs a usage reader and a limit signal under [ADR 0008](docs/decisions/0008-local-fallback.md). Changes to the Grok adapter or its sandbox must update [ADR 0009](docs/decisions/0009-grok-adapter.md) and repeat its probe.

UI mockups follow the user's Excalidraw workflow. Architecture and flow diagrams use Mermaid and are committed alongside their explanatory documents.
