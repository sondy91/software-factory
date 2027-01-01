# AS-56 evaluation preflight (reference)

> Reference for the original evaluation and the low-level coordinator commands. To operate the factory, use the [daily guide](../README.md), [setup](SETUP.md), and the [service guide](FACTORY-SERVICE.md). Those pages take precedence where this one differs.

This first slice checks a single selected issue against the factory's current Linear policy. It makes one GraphQL query and does not start Symphony, create a workspace, change Linear state, or publish to GitHub. Run the fixture tests with Node.js 24.

```sh
node --test scripts/factory-preflight.test.mjs
```

## macOS evaluation setup

1. Review the planning PR tracked by AS-55 before authorizing live evaluation.
2. Select a disposable scratch repository and a separate fixture issue in the Software Factory project. Austin sets the fixture to Todo, assigns it to himself, adds bounded acceptance criteria, and applies the `factory-eval` label.
3. With a read-only Linear personal API key scoped to team AS provided to the current shell as `LINEAR_API_KEY`, run the preflight against the fixture's Linear UUID. Exit 0 means eligible at the time of the read. Exit 1 means ineligible. Exit 2 means the check could not be completed. Review the fixture's acceptance criteria separately.

```sh
node scripts/factory-preflight.mjs '<fixture-issue-uuid>'
```

## Pinned upstream candidate

Evaluate [OpenAI Symphony at commit be10a1b](https://github.com/openai/symphony/tree/be10a1b79df723d6d7612b5651c8522704dafb2e). Its source declares Apache-2.0 and includes a NOTICE. Keep the upstream checkout separate and retain applicable notices if upstream source is incorporated. The pinned mise configuration specifies Erlang 28 and Elixir 1.19.5-otp-28. Record the actual macOS, CPU, Erlang, Elixir, and Codex versions on the evaluation host.

## Before dispatch

A successful preflight is a point-in-time eligibility check, not an authorization for a later dispatch. The patched Symphony adapter independently refreshes the selected issue and revalidates eligibility before dispatch. Verify that the configured UUID is the intended fixture's Linear UUID and that a second labeled Todo issue cannot dispatch. The patch disables the agent's raw Linear GraphQL tool.

Observe the run and capture a controlled restart with the same work root and attempt marker retained; verify that the restart does not repeat the attempt. Leave publishing and all Linear writes to the operator: pushing and draft PR creation require explicit authorization for the selected scratch remote, and moving the fixture to In Review requires a linked PR, evidence, and passing required CI on the exact commit. The operator must refresh the fixture before state changes and verify the resulting state. Record the run and restart evidence and the reuse/adapt/build decision under AS-56.

## Run the patched evaluation

### Coordinated single-issue run

The host coordinator joins the existing preparation, worker, snapshot, commit, and publisher steps. It still requires an explicitly selected eligible issue and a separately approved push. Set `LINEAR_API_KEY` and the dedicated `CODEX_HOME` (default `~/.software-factory/codex` when unset; authenticate it first), then start with a new absolute run root outside the checkouts:

```sh
elixir scripts/factory_run.exs start --repo owner/repository --base main \
  --issue-id '<issue-uuid>' --issue-url '<linear-issue-url>' \
  --upstream /path/to/patched-symphony --root /path/to/new-run --timeout 900
```

The coordinator preserves the run, a bounded worker report, and controller output. The run directory and output may contain sensitive information: keep them private and review before sharing. Basic secret-pattern checks are not a complete sanitizer. If a run fails or times out, inspect the logs and confirm the controller and worker processes have stopped before any recovery; do not delete its attempt marker or blindly retry. Each new run root permits another attempt.

The launcher also acquires an atomic issue claim under `~/Library/Application Support/SoftwareFactory/claims`. Runs using the same macOS account and home directory cannot dispatch that issue concurrently, even with different work roots. A normal controller exit releases the claim; an error, interruption, or incomplete setup retains it. This is a single-host, single-account guard, not a distributed lock or protection against another account, a different home directory, or a launcher that bypasses it.

To recover a retained claim, inspect its work-root and launcher-pid files, the controller lock, logs, and worker processes. Confirm independently that the launcher, controller, and worker have all stopped; a missing PID alone does not establish that its children stopped, and a reused PID needs investigation. Once reconciled, archive the claim with a short non-sensitive evidence note:

```sh
bash scripts/factory_claim.sh reconcile '<issue-uuid>' \
  --confirmed-stopped-and-reviewed 'Operator verified the run and all processes stopped'
```

The command refuses a currently present recorded launcher PID and retains an archive of the claim and note. It does not kill processes or remove the prior run's attempt marker. The operator remains responsible for checking child processes and side effects before allowing another attempt. A `.reconcile-<issue-uuid>` directory left after an interrupted reconciliation blocks another reconciliation; inspect the claim, archive and running processes, then remove that empty guard only after confirming no reconciliation is running.

If the worker reports a blocker, review its original report and resolve the actual problem on the host. For example, install locked dependencies with `npm ci --ignore-scripts` in the worker workspace. Record the operator's resolution and run the host quality gate:

```sh
elixir scripts/factory_run.exs resolve --root /path/to/new-run \
  --evidence 'Installed locked dependencies and resolved the reported validation blocker'
```

Resolution preserves the original report and binds the reviewed changes to it; it is an operator judgment, not automatic proof that every blocker was addressed. The host executes the repository's QA scripts, so use a trusted repository and inspect worker changes first. Preview the candidate and commit only the reviewed hash:

```sh
elixir scripts/factory_run.exs snapshot --root /path/to/new-run
elixir scripts/factory_run.exs commit --root /path/to/new-run \
  --snapshot-sha '<reviewed-sha256>' --message 'docs: clarify preflight'
elixir scripts/factory_run.exs plan --root /path/to/new-run --evidence 'QA passed'
```

Review the plan and obtain explicit authorization for its push. Repeat the plan inputs with `publish --approve '<approval-sha256>'` to push and open the draft. A failed publication may already have created a remote branch or PR; inspect remote state before retrying. CI, review, issue transitions, and merging remain separate operator steps.

### Automatic pickup

Day to day, use the [service](FACTORY-SERVICE.md) and `factory release` or `factory retry` instead of archiving records by hand.

Set an issue in the Software Factory project to Todo, assign it to Austin, and add the team’s `factory-run` label to opt it in. Resolve its blockers and give the description an `Acceptance criteria` heading followed by the criteria. Keep the description to 8,000 bytes or less. Use `factory-eval` for individually selected evaluations.

Set `LINEAR_API_KEY` to a credential with read and write access to team AS, and use the dedicated `CODEX_HOME`. The same key can cover queue lookup, claim and review synchronization. For separate credentials, store the writer in your macOS login Keychain as `software-factory-linear-write`, with your macOS short username as the account. The controller uses that item as a write override when present. Check credential availability with `node scripts/factory-preflight.mjs --require-writer`. Then prepare the pinned Symphony checkout with the patch below and run these commands from the factory checkout using the pinned toolchain:

```sh
elixir scripts/factory_queue.exs dry-run
elixir scripts/factory_queue.exs run-once /path/to/patched-symphony
elixir scripts/factory_queue.exs watch /path/to/patched-symphony
```

The dry run lists the next candidate and reasons for skipping other issues. Selection uses priority, then oldest creation time, then issue UUID. Each dispatch starts from the current `origin/main` of `sondy91/software-factory` and rechecks eligibility before starting the worker. The watcher waits 60 seconds between attempts. The queue allows one active dispatch across invocations using the same macOS account and home. Manually selected runs use the separate per-issue claim described above.

In the dry-run JSON, `"candidate": null` together with `"busy": false` means there is no eligible unattempted issue. `"busy": true` means an active or unreconciled attempt prevents dispatch, even when the dry run lists a candidate.

The host moves the issue to In Progress after acquiring the exclusive issue claim and rechecking its eligibility. When a dispatch prints `ready_for_review`, use its run path with the coordinator’s snapshot and review commands above. The worker leaves its changes uncommitted. The run directory contains the worker report and controller output.

The private registry under `~/Library/Application Support/SoftwareFactory/queue` records each attempted issue in `dispatches/<issue-uuid>/`. A later poll skips that issue even if it remains eligible in Linear. If a dispatch prints `needs_attention` or a subsequent invocation reports an active dispatch, inspect `active/intent.json` if present, the dispatch record, the run, and the separate per-issue claim. After confirming the launcher, controller, and worker have stopped and reviewing the result, archive the `active` directory outside the registry to resume the queue. Keep the dispatch record in place. For an intentional retry of that same issue, reconcile any retained claim with the command above and archive the dispatch record as well. Preserve the original run for review.

### Preparing the Symphony checkout

Apply the [single-issue adapter patch](../eval/symphony-single-issue.patch) to a separate upstream checkout at the pinned commit. From that checkout, use mise to install the pinned toolchain and run the focused test.

```sh
git apply /path/to/software-factory/eval/symphony-single-issue.patch
cd elixir
mise install
mise exec -- mix setup
mise exec -- mix test test/symphony_elixir/factory_evaluation_test.exs
```

On the Mac, provision an isolated Codex profile in an absolute `CODEX_HOME` directory, authenticate it, and keep it free of external tools and publishing credentials. Prepare a fresh scratch checkout from the selected GitHub repository and base; the path must not already exist. The command fetches the remote base, records its exact SHA and selected issue, and leaves the source detached. It does not modify an existing checkout:

```sh
elixir scripts/prepare_factory_run.exs --repo 'owner/repository' --base main \
  --issue-id '<fixture-issue-uuid>' --scratch /absolute/path/to/new-scratch
```

Use an empty work directory outside all checkouts. Run the launcher from the Software Factory checkout with the read-only Linear key in the environment. It verifies the scratch repository identity, selected issue, clean detached checkout and recorded SHA, and checks the remote base again before dispatch. A failed clone may leave a partial directory for inspection; never overwrite it automatically. The evaluation hook creates the issue branch in a separate worker clone and removes its remote.

```sh
bash scripts/run-symphony-eval.sh /path/to/symphony /path/to/scratch /path/to/run \
  '<fixture-issue-uuid>' --i-understand-that-this-will-be-running-without-the-usual-guardrails
```

The final flag is the pinned upstream CLI's experimental-use acknowledgement. The workflow configures workspace writes and disables shell network access. Verify the actual macOS sandbox before using credentials. The launcher checks the exact upstream commit, verifies the adapter patch is present, reruns preflight, and starts a single controller with the dedicated workflow. There is no dashboard listener in this configuration.

The adapter queries just the selected issue and revalidates it on refresh. It rejects a partial response or incomplete blocker data and disables the agent's raw Linear tool. The worker clones from the local scratch checkout, removes its Git remote, and gets one attempt per issue in that work root. The attempt marker is outside the issue checkout. The evaluation blocks completed or failed attempts for operator review; the marker prevents redispatch after restart. Stop the controller after the attempt and preserve the workspace, session transcript, and logs. Keep the same work root on restart to preserve the attempt marker. After abnormal termination, verify the old process is gone before clearing a stale controller lock. Keep the attempt marker during the restart probe.

## Hand the result to review

In a manually selected evaluation, the fixture stays in Todo while Symphony runs. After the controller stops, re-read the fixture and record In Progress when taking over the result. Automatic queue claims already record In Progress. Review the worker's changes and test output. The worker leaves its result uncommitted because Codex protects `.git`. Install the locked dependencies in the worker checkout using `npm ci --ignore-scripts`, then preview the complete candidate snapshot, including new non-ignored files:

```sh
elixir scripts/commit_factory_result.exs --preview --workspace /path/to/worker \
  --issue-id '<issue-uuid>' --base-commit '<base-sha>'
```

From this factory checkout, run the host-side handoff with the verified issue UUID, the recorded base SHA, the reviewed hash and a conventional commit message:

```sh
elixir scripts/commit_factory_result.exs --workspace /path/to/worker \
  --issue-id '<issue-uuid>' --base-commit '<base-sha>' \
  --diff-hash '<reviewed-sha256>' --message 'docs: clarify preflight'
```

The preview uses a temporary Git index, prints the patch and its snapshot hash, and leaves the real index untouched; Git may write local objects while building the snapshot. The handoff rejects unexpected branches, bases, staged changes, changed snapshots, and changed symlinks or submodules; it runs `npm run qa` and checks the snapshot again before staging and committing. Ignored files are excluded; inspect them separately when relevant. If changes race staging, the handoff stops with the index retained for inspection. The commit is operator-created, not a worker commit. QA executes the checked-out repository's scripts on the host: use only the reviewed, trusted scratch repository. If a hook or commit fails, inspect the index before retrying. Preserve worker feedback as a proposal, not permission to change access.

## Preview and publish the draft PR

Before publication, the host operator verifies `gh auth status` and Git SSH access without printing credentials or asking the worker to access them. Select a trusted GitHub repository and verify that the issue UUID and Linear URL come from the same refreshed issue record. Preview the exact publication plan with the committed worker workspace, target base, full commit SHAs, and reviewed evidence:

```sh
elixir scripts/publish_factory_result.exs --workspace /path/to/worker \
  --issue-id '<issue-uuid>' --issue-url '<linear-issue-url>' \
  --repo 'owner/repository' --base main --base-sha '<base-sha>' \
  --commit '<operator-commit-sha>' --evidence 'QA passed; see run logs'
```

The preview prints a plan and its approval hash. After Austin explicitly authorizes that specific push, repeat the exact command with `--approve '<approval-sha256>'`. The program verifies the clean branch and commit, checks the remote base and branch, pushes the selected commit without force, verifies remote state, and creates a draft PR. It reuses an existing matching draft after an interrupted attempt; mismatches stop for manual reconciliation. The operator must verify the issue-to-UUID mapping, commit provenance, and test evidence; the publisher does not independently establish those facts. The approval hash binds the reviewed inputs but is not an authorization system. The preview itself makes no external writes.

The remote checks and push are separate operations, so a concurrent remote writer may race them; use a dedicated branch and reconcile any unexpected remote result. A failure after push or PR creation can leave an external side effect: inspect the remote before retrying. For Software Factory runs, drafts remain In Progress. Complete [independent review](INDEPENDENT-REVIEW.md) and verify CI, then run `elixir scripts/factory_run.exs sync-review --root <run> --evidence 'same reviewed evidence' --approve '<approval-sha256>'`. Synchronization first re-verifies the independent pass, promotes the draft with `gh pr ready` only when the exact head and base still match and required checks pass, re-reads GitHub to confirm the PR is non-draft at the reviewed head, and only then sets Linear to In Review. A green draft without a pass, or failing checks, stays a draft with Linear In Progress. Retrying after an interrupted promotion re-verifies the ready PR instead of promoting again. The standalone publisher creates the draft; promotion and review synchronization run through the run coordinator.

Prepare a reviewable draft PR payload from the worker checkout. Use the issue UUID and URL from the same verified Linear record. Use the scratch base SHA recorded before launch and the worker SHA reported after the run. Supply a short, reviewed evidence summary.

```sh
node scripts/prepare-factory-handoff.mjs \
  --workspace /path/to/run/AS-61 \
  --issue-id '<fixture-issue-uuid>' \
  --issue-url '<fixture-linear-url>' \
  --base main --base-commit '<scratch-base-sha>' --commit '<worker-sha>' \
  --evidence 'git diff --check passed'
```

The command checks the issue branch, clean worktree, and one non-empty worker commit directly on the recorded base. Review the emitted draft payload before publishing from the host. The JSON includes the two SHAs for comparison and the GitHub request fields under `pullRequest`. Before opening the draft, confirm that the pushed worker branch and intended base still point to those SHAs.

Record the actual process layout, elapsed time, resource use, sandbox behavior, and restart outcome. Use that evidence to decide which operator steps should become controller-owned operations.

## Worker proposals for Austin's review

The coordinator's `review` command preserves a private, immutable
`operator-review.json` beside `run.json`, including issue key/UUID, run directory
identity (SHA-256 of its absolute path), the original bounded report, its digest, and worker proposal categories:

```sh
elixir scripts/factory_run.exs review --root /path/to/new-run
```

This collection command also works without a successful outcome, so Austin can
review failed or blocked attempts. It does not run quality checks, resolve blockers,
retry execution, grant access, change policy, or contact external services.
Successful handoff validation also collects this review record. Austin must inspect
the record locally; no notification service or automatic proposal execution exists.

Workers keep the existing five-field `.factory-worker-report.json` contract. They
may additionally write `.factory-worker-proposals.json` using this shape:

```json
{
  "issue": "AS-66",
  "proposals": [
    {
      "category": "quality_failure",
      "observation": "Local validation exited nonzero",
      "impact": "Changes need further validation",
      "evidence": "npm run qa: exit 1, formatter mismatch",
      "remedy": "Apply formatting and rerun; operator decides any next action"
    }
  ]
}
```

Categories are `quality_failure`, `access_request`, and `improvement_suggestion`.
Use separate entries for distinct problems. Evidence must be a short sanitized
observation, not raw logs; the remedy may explicitly state uncertainty. Maximum:
ten entries, 1,000 bytes per nonempty string, and 16 KiB per input file. Extra keys,
invalid categories, control characters, symlinks, malformed files, and common
credential/email patterns are rejected without echoing their contents. The same
control-character restriction applies to the original report. These checks reduce
exposure but cannot guarantee detection of arbitrary secrets or personal data;
workers must sanitize text and Austin must review before sharing it.

A missing optional proposals file is accepted and recorded as `not supplied`;
legacy improvement text is retained without guessing its category. A missing or
invalid required worker report prevents collection. Rejected proposal contents are
not copied into the review record. The original private workspace remains for
manual investigation. Conflicting saved records require reconciliation and are
never silently replaced. Collect only after the worker has stopped writing files.

Keep both worker files out of Git. Retain the private run directory (review record,
original report, and run identity) until Austin finishes review and reconciliation;
then Austin may delete it under the local evidence-retention policy. There is no
automatic expiry or centralized archive. Preserve a separately sanitized summary
in `docs/evidence/` only when needed for a reviewed decision. No proposal constitutes
approval: any permission, retry, policy change, or external action requires its
own operator decision under the existing gates. Grouped, unmeasured friction
signals from committed sources are reviewed in
[WORKER-FRICTION-REVIEW.md](WORKER-FRICTION-REVIEW.md); that review approves
nothing.
