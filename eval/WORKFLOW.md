---
tracker:
  kind: linear
  provider:
    project_slug: software-factory-e5edc669c648
    assignee: 5d1cde63-c19f-4de7-b168-031ea547bee4
    api_key: $LINEAR_API_KEY
  required_labels:
    - factory-eval
  active_states:
    - Todo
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
  before_run: |
    set -eu
    mkdir "$FACTORY_EVAL_WORK_ROOT/.attempt-$FACTORY_EVAL_ISSUE_ID"
agent:
  max_concurrent_agents: 1
  max_turns: 1
codex:
  command: env -u GH_TOKEN -u GITHUB_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN codex app-server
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

Run the relevant local tests, commit the result to the current scratch branch, and report the commit and test evidence. Leave all Linear state and GitHub operations to the host operator.
