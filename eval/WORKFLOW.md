---
tracker:
  kind: linear
  provider:
    project_slug: software-factory-e5edc669c648
    assignee: 5d1cde63-c19f-4de7-b168-031ea547bee4
    api_key: $LINEAR_API_KEY
  active_states:
    - Todo
    - In Progress
  terminal_states:
    - Done
    - Canceled
    - Duplicate
workspace:
  root: $FACTORY_EVAL_WORK_ROOT
hooks:
  after_create: |
    set -eu
    git clone --no-local --no-tags -- "$FACTORY_EVAL_SOURCE" .
    git remote remove origin
    git switch -c "factory-eval/$FACTORY_EVAL_ISSUE_ID"
    printf '/.factory-worker-report.json\n/.factory-worker-proposals.json\n/.factory-worker-access.json\n' >> .git/info/exclude
    if [ -n "${FACTORY_EVAL_NODE_MODULES:-}" ] && [ ! -e node_modules ] && git check-ignore -q node_modules/x; then
      cp -cR "$FACTORY_EVAL_NODE_MODULES" node_modules 2>/dev/null || { rm -rf node_modules; cp -R "$FACTORY_EVAL_NODE_MODULES" node_modules; }
    fi
  before_run: |
    set -eu
    mkdir "$FACTORY_EVAL_WORK_ROOT/.attempt-$FACTORY_EVAL_ISSUE_ID"
agent:
  max_concurrent_agents: 1
  max_turns: 1
codex:
  command: /bin/bash "${FACTORY_EVAL_CODEX_LAUNCHER:?}"
  approval_policy: never
  thread_sandbox: workspace-write
  turn_sandbox_policy:
    type: workspaceWrite
    networkAccess: false
---

# Single-issue evaluation

Implement the selected scratch task in this workspace.

- Issue: {{ issue.identifier }}
- Title: {{ issue.title }}
- Description: {{ issue.description }}

Run the relevant local tests and report the results. In this repository `npm run qa` is the main check. Keep changes inside the workspace, avoid trailing whitespace, and end files with a newline. Do not read files outside the workspace. Leave the changes uncommitted: the host operator reviews the diff, runs the quality gate, and creates the commit. Leave all Linear state and GitHub operations to the host operator. If the issue asks you to commit, explain that the evaluation uses this operator handoff instead.

When the factory provides a Hex bundle, run the verified installer inside the sandbox from the selected project directory:

```sh
cd "$FACTORY_EVAL_HEX_PROJECT"
elixir "$FACTORY_EVAL_HEX_INSTALLER" install "$FACTORY_EVAL_HEX_BUNDLE"
```

If the project needs a different lockfile or the installer fails, report the blocker so the operator can stage the exact dependencies. Keep Hex offline.

If a check fails, access is denied, or you notice an inefficiency, include a short
improvement report in your final response: what happened, its impact, relevant
evidence, and a proposed remedy (or what remains uncertain). Distinguish a failed
quality check from an access request. A proposal does not authorize a permission
or policy change; leave that decision to the operator. Do not include secrets.

Before finishing, write `.factory-worker-report.json` in the workspace with exactly
these JSON fields: `issue` (the issue identifier), `status` (`ready` or `blocked`),
`summary` (what happened), `tests` (commands and results), and `improvement` (a
proposed remedy or `none`). Use short, non-empty, single-line strings with no email
addresses, credentials, or sensitive data, and leave the file in place for operator review. Do not add it to Git.

When you have a problem, access request, or improvement idea, also write
`.factory-worker-proposals.json` with `issue` and a `proposals` array. Each item
must contain only `category` (`quality_failure`, `access_request`, or
`improvement_suggestion`), `observation`, `impact`, `evidence`, and `remedy`.
Use concise single-line strings, at most ten proposals, with no secrets, personal
data, or raw logs. Explain uncertainty when needed. These are suggestions for the
operator, never authorization to change access or take another action. Leave this
file uncommitted; omit it if you have no proposals.

If you need the operator's recorded base revision, you may also leave
`.factory-worker-access.json` with exactly `id`, `run`, `operation`, `target`,
`reason`, `evidence`, and `expires_at`. Use the environment variable
`FACTORY_EVAL_RUN_BINDING` for `run`, `read` for `operation`, and `run.base_sha`
for `target`; the expiry is a Unix timestamp no more than 300 seconds ahead.
Use short single-line text with no secrets. This is a request, not approval. The
operator reviews it after your turn and may relay a result separately; the current
single-turn evaluation does not automatically resume you. Do not add it to Git.
