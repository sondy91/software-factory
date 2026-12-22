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
  before_run: |
    set -eu
    mkdir "$FACTORY_EVAL_WORK_ROOT/.attempt-$FACTORY_EVAL_ISSUE_ID"
agent:
  max_concurrent_agents: 1
  max_turns: 1
codex:
  command: env -u LINEAR_API_KEY -u GH_TOKEN -u GITHUB_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN codex app-server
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

Run the relevant local tests and report the results. Edit this workspace normally. The sandbox protects this workspace's `.git`, so commit atomically and often in the mirror clone at `$FACTORY_EVAL_MIRROR` instead: after each logical checkpoint that works and passes its tests, sync the workspace into the mirror with `rsync -a --delete --exclude='.git' --exclude='.factory-*.json' ./ "$FACTORY_EVAL_MIRROR"/`, then `git -C "$FACTORY_EVAL_MIRROR" add -A` and commit with a semantic conventional message (`<type>: <description>`, imperative mood). One logical change per commit. Do not push and do not change Linear or GitHub state. At the end, the workspace tree must match the mirror HEAD. If `$FACTORY_EVAL_MIRROR` is unset, leave the changes uncommitted: the host operator reviews the diff, runs the quality gate, and creates the commit.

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
proposed remedy or `none`). Use short strings, include no credentials or sensitive
data, and leave the file in place for operator review. Do not add it to Git.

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
