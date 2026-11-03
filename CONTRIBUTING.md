# Contributing

## Workflow

1. Read [the plan](docs/PLAN.md), [architecture](docs/ARCHITECTURE.md), and applicable decision records.
2. Use a Linear issue with observable acceptance criteria and a priority. Assign a cycle when one exists; do not invent cycle IDs or silently change team settings.
3. Create the branch using the issue's `gitBranchName`. Use an isolated Git worktree for each concurrent agent working in this repository.
4. Implement only the current approved phase. Update README, CONTRIBUTING, AGENTS, and decisions when behavior or scope changes.
5. Run the checks appropriate to the change and record the evidence. Runtime assertions require actual execution; simulated results must be labeled.
6. Make atomic conventional commits: `<type>: <description>`. Allowed types: feat, fix, chore, docs, style, refactor, perf, test.
7. Get explicit confirmation before pushing, force-pushing, or destructive Git operations. GitHub is the primary remote; any GitLab mirror is configured later.
8. Open a GitHub PR linked to the issue after publication is authorized. Required CI and review must pass before merge. Leave the issue open until the work has passed the applicable review/merge gate.

## Documentation checks

For documentation changes, verify relative Markdown links and all Mermaid blocks, then run:

```sh
git diff --check
```

The `.mmd` files in [docs/diagrams](docs/diagrams) must match the corresponding fenced blocks in [ARCHITECTURE.md](docs/ARCHITECTURE.md). GitHub renders the Markdown blocks; standalone sources support other Mermaid renderers.

There is no application test suite or CI pipeline yet. Add useful checks with the first runtime slice rather than placeholders that only assert scaffolding exists.

## Evidence and boundaries

Each runtime phase should record the exact revision and tool versions, commands, expected/observed results, failure behavior, resource measurements, and a conclusion against its exit gate. Store sanitized reports in `docs/evidence/` when that phase begins. Keep raw logs, workspaces, artifacts, and credentials outside version control.

Planning authorization does not authorize provisioning, paid services, real autonomous runs, or unattended repository writes. Evaluation must preserve the user's push-confirmation rule unless a specific sandbox run is explicitly authorized in advance.

UI mockups are deferred until a user interface is in scope. Follow the user's Excalidraw workflow then. Architecture and flow diagrams use Mermaid and are committed alongside their explanatory documents.
