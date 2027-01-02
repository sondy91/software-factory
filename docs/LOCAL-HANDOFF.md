# Continue a stopped task with MTPLX

This is the manual path. For automatic switching of queued work, see [ADR 0008](decisions/0008-local-fallback.md).

Run from a trusted operator checkout on the Mac. Stop hosted Codex and inspect its children, pending commands, edits and external effects. Keep the controller paused during reconciliation. Never confirm while any writer may still be alive. Interactive sessions outside the factory rely on this manual check.

For interactive Codex work, run these commands in the task repository, setting `handoff` to the absolute path of the trusted script.

```sh
handoff=/path/to/software-factory/scripts/local_handoff.exs
elixir "$handoff" save manual
mtplx status
elixir "$handoff" plan manual
elixir "$handoff" start manual --confirmed-stopped-and-reviewed REVIEWED_DIGEST
```

Replace `REVIEWED_DIGEST` with the plan output only after reviewing the selected model, checkpoint, permissions and workspace. The digest binds the operator decision to the checkpoint and model. It cannot authenticate the caller. Enter five reviewed lines for the task, existing changes, test commands and outcomes, remaining work and next action. Keep secrets and transcripts out. Pattern checks catch only some credentials. The private `local-handoff.json` lives in the worktree's Git directory or the factory run root. It records branch, HEAD and workspace alongside the summaries. Review uncommitted files again before starting since their contents are not copied or pinned.

After a manual session, verify the process and all descendants have stopped. Archive both `local-handoff.json` and `local-session.json` from `git rev-parse --absolute-git-dir` into a fresh private directory before saving another checkpoint. Inspect a retained `local-writer.lock` before clearing it. Never reuse an intent after an uncertain exit.

For a blocked queue ticket use the original absolute run directory in both commands. First verify the dispatch still belongs to this issue and no delivery has begun. Use the existing claim reconciliation procedure for stale claims. Only original queue dispatches without a scoped access request are eligible. Scoped work must follow the existing access-decision procedure. Explicit operator confirmation is required for each start. A stopped native session, matching outcome and blocked worker report are required. Review the operator record and checkpoint before authorizing launch.

```sh
elixir "$handoff" save "$RUN_ROOT"
elixir "$handoff" plan "$RUN_ROOT"
elixir "$handoff" decide "$RUN_ROOT" approve REVIEWED_DIGEST
elixir "$handoff" start "$RUN_ROOT" --confirmed-stopped-and-reviewed REVIEWED_DIGEST
```

With no model argument the controller requires exactly one loaded model on one backend: MTPLX at `http://127.0.0.1:8000/v1/models` or Ollama at `http://127.0.0.1:11434/api/ps`. The plan prints the selected model on stderr. To pin a model, append the same `mtplx/<model-id>` or `ollama/<model-id>` to plan, decide and start. Namespaced IDs such as `mtplx/Youssofal/Inkling-2-Mini-MTPLX-Bare-Speed` and `ollama/muse-glimmer-1.5:30b-nvfp4-262k` are supported. A changed selection invalidates the digest. The explicit model must also report loaded at launch. When a single-model MTPLX server omits the loaded field, the controller requires a successful loopback health response with the same model ID and no negative loaded flag. The controller checks readiness again under the workspace lock and binds approval to the exact checkpoint bytes used for the prompt. The controller never falls back to another provider or starts a server.

This handoff supports MTPLX (port 8000) and Ollama (port 11434), both through the local Codex `responses` provider on loopback. Use a trusted local server. The workspace sandbox limits worker commands and does not constrain the inference server. Ollama completion through this path is not yet verified end to end; MTPLX completion is proven (see AS-100 note below).

Install Codex on the trusted PATH. The launcher creates a dedicated `local-home-<attempt>` in the private run or Git directory. Retain this with the attempt until operator reconciliation. The launcher disables plugins, apps and agent delegation and ignores user configuration. The local provider is configured explicitly. The ephemeral Codex exec session uses workspace-write, noninteractive execution, disabled shell network and a five-minute deadline. The Codex client itself needs loopback access. Use the same isolated operator environment as for hosted continuation.

If preflight fails, check the MTPLX server and exact loaded model ID, then repeat start. No model is downloaded. After intent creation, failures require process and claim reconciliation. The exclusive intent records the requested model in `local-session.json` or the shared factory `continuation.json`. Factory execution also acquires the existing issue claim and controller lock. Preserve the original dispatch and hosted report. Archive intent only after operator reconciliation, including on success. The factory delivery gate stays closed until then.

For live verification record the hosted session, observed local model from Codex and the local server, resulting diff and independently rerun checks in operator evidence. An intent or zero exit alone cannot establish completion. Use normal snapshot, resolution, review and publication gates. Follow the [continuation reconciliation procedure](SCOPED-ACCESS.md) before delivery.

In AS-100, hosted Codex prepared the handoff. Ollama loaded `qwen3.8:27b-mlx` and ran the 11 baseline continuation tests, then reached the deadline before editing. After process and claim reconciliation, `mtplx/mtplx-qwen4-35b-a3b-optimized-speed` added a checkpoint mismatch assertion in the same workspace and passed the 11 tests. This proves local completion with MTPLX. A later manual smoke with `ollama/muse-glimmer-1.5:30b-nvfp4-262k` completed a disposable task end to end (created `result.txt` with `OLLAMA_OK`, 8,893 tokens, only that untracked file). Ollama completion on a real factory run remains unverified.

A separate manual check exercised the MTPLX 3 health fallback on the Mac. Hosted Codex prepared an isolated checkout with one passing readiness test. After explicit operator approval, the checkpoint launched `mtplx/mtplx-inkling-2-mini-bare-speed` through the local server. The worker added a regression for a health response naming another model. The worker and host each ran both tests successfully. The checkout stayed on its original branch and commit. The worker left one empty temporary file. The host stopped the server after verification. This test used a disposable manual checkout. Claimed concurrency tests use real launchers with simulated workers.

For factory work, only the isolated operator may record the explicit workspace-write decision. Use `deny` to decline. A grant expires in ten minutes and is consumed once. A prior scoped access request or journal disallows this path. A read decision never authorizes a local writer.

Even after a successful exit, and after any failed or timed-out launch, stop all descendants, reconcile the issue claim and inspect the controller and writer locks. If consumption succeeded but intent creation failed, the decision is spent even when no intent exists. Record which files exist and archive only the present local decision, consumption record, intent and checkpoint together in a new private attempt directory after review. Preserve the original dispatch, report and all scoped access records. A retry requires a new checkpoint and decision. Keep the permanent `spent-<digest>` receipt in the run root. After confirming every descendant stopped, archive the claim via the claim reconciliation procedure and remove only the verified empty controller and Git `local-writer.lock` directories. Manual sessions retain the Git writer lock too. Each save generates a random attempt identifier bound to the decision digest, even if the summaries are identical. Older checkpoints without an attempt identifier must be reconciled and replaced. Never clear a denial to retry without a new operator decision.

## Return a local task to hosted Codex

This is the reverse direction (AS-122), on the same Mac and the same factory
run root. The local checkpoint and local intent stay in place as evidence.
A new checkpoint records the previous local attempt and the actual local
model, plus a distinct hosted return attempt. Run it only after the local
writer, its descendants, the controller lock and the issue claim have been
reconciled. `plan` rechecks hosted Codex usage with `FactoryUsage`; a limited,
unknown or stale reading keeps the checkpoint and writes no decision. The
operator decision is also the data-sharing approval for sending the sanitized
checkpoint and existing worktree to hosted Codex. Start rechecks usage, the
decision, the checkpoint bytes and the local checkpoint hash under no live
local writer, consumes the decision once, writes a hosted return intent
first, and then uses the existing hosted launcher fences. Nothing commits or
opens a pull request, so snapshot, resolution, review and publication gates
are unchanged. On failure the intent, consumed decision, locks and claim are
retained for reconciliation; archive them together and save a fresh
checkpoint for any retry.

```sh
elixir "$handoff" save "$RUN_ROOT"
elixir "$handoff" plan "$RUN_ROOT"
elixir "$handoff" decide "$RUN_ROOT" approve REVIEWED_DIGEST
elixir "$handoff" start "$RUN_ROOT" --confirmed-stopped-and-reviewed REVIEWED_DIGEST
```

Use `scripts/hosted_return.exs` in place of `local_handoff.exs` for these
four commands. The digest binds the hosted model, checkpoint, run binding,
previous local attempt and previous local model. Entering five reviewed
lines follows the same credential and transcript exclusions as the local
checkpoint. After a successful return, reconcile the hosted launcher locks
and claim before any further writer, and verify checks on the host.

The `scripts/hosted_return_test.exs` suite proves continuity with stubbed
launchers only. For live evidence, an operator runs the gated `:live` test
with real hosted Codex and a dedicated profile:

```sh
HOSTED_RETURN_LIVE=1 HOSTED_RETURN_LIVE_CODEX_HOME="$dedicated_codex_home" \
  HOSTED_RETURN_LIVE_LOCAL_MODEL="ollama/<loaded-model>" \
  elixir scripts/hosted_return_test.exs
```

The selected local model must already be loaded. The test runs real local and
hosted workers against a disposable task with synthetic factory run metadata.
It checks that local bytes survive and the hosted worker creates a separate
result. It requires `npm run qa` to pass on the host. The private disposable
run root is printed and retained, including on failure; reconcile any retained
locks before reuse and handle the raw output as sensitive. The sanitized evidence
file is also in that root. Do not cite the simulated suite as a live hosted
return.

## macOS sandbox verification

From a disposable Git checkout, run this probe under the trusted local profile. It should create `allowed` and deny both the protected Git write and loopback bind. Check tool integrations separately. This probes the Codex command sandbox, while provider requests run in the client.

```sh
codex sandbox -c 'sandbox_mode="workspace-write"' -c sandbox_workspace_write.network_access=false -- python3 - <<'PY'
import pathlib
import socket
pathlib.Path("allowed").touch()
for operation in (lambda: pathlib.Path(".git/forbidden").touch(),
                  lambda: socket.socket().bind(("127.0.0.1", 0))):
    try:
        operation()
    except PermissionError:
        continue
    raise RuntimeError("sandbox permitted a prohibited operation")
PY
```

## MTPLX smoke test

With Inkling 2 Mini Bare Speed loaded, the default plan selected `mtplx/Youssofal/Inkling-2-Mini-MTPLX-Bare-Speed`. The first request exposed an unsupported hosted web search tool. With web search explicitly disabled, the real Codex session completed a disposable manual handoff. The operator check found only untracked `result.txt`, containing the eight bytes `MTPLX_OK`. No commit was created by the worker.
