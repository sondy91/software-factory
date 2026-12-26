# AS-136: container dispatch containment

The verified starting revision is `bca5bc0ef9e70f1fd40b7b86ad91c5b4e1d3c910` (PR #51). Container dispatch remains disabled at both the coordinator and shell entry points. Existing container runs are also blocked from delivery and review synchronization until quarantine is available. This is containment, not proof of isolation or a completed replacement.

The worker was given the broker directory containing the GitHub token and SSH private key. Its prompt also allowed broker push and draft creation without the operator approving a publication plan. The broker pushed workspace `HEAD` but returned the request's SHA without comparing them. A worker-controlled Git workspace also makes mounting secrets only into the broker insufficient as a complete fix.

Before re-enabling, prove worker credential and filesystem isolation, egress and cancellation, exact candidate and base binding, and explicit operator approval of publication with disposable fixtures. Reconcile any uncertain prior runs and credentials separately. Do not run the disabled path against a real issue.

Verification in a disposable checkout on macOS: `elixir scripts/factory_run_test.exs` passed 27 tests, including rejection at both entry points before worker launch. `npm run qa` and `pre-commit run --all-files` passed on the unmodified starting revision. `npm run qa:elixir` on that revision failed two service cleanup tests (157 of 159 passed) under the execution sandbox; the cause is not established. The local toolchain was Elixir 1.20.5 / OTP 29, not the documented 1.19.5 / OTP 28.5. A later `npm run qa:elixir` run outside the tool sandbox passed all 161 tests on the containment branch; this does not establish the cause of the earlier failures. These tests do not prove Docker isolation or cancellation.

## Synthetic container fixture

On macOS 27.3 (arm64), Docker CLI 29.10.0, run `bash scripts/container_isolation_fixture.sh` with Docker access. On the local image `factory-worker-spike:1` (`sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a`), it passed on 2026-12-26. The fixture mounted only a disposable writable workspace, used a read-only root, dropped capabilities, disabled networking, and did not pass host credentials or the Docker socket. It checked that a synthetic secret was not inherited, workspace writes worked, a root filesystem write failed, and an outbound connection failed. It then removed the running container and checked that it no longer existed.

This is a synthetic Docker test, not a production dispatch or a test of model-provider connectivity, host-file secrecy in general, broker behavior, Docker daemon compromise, cancellation under controller failure, or the final candidate publication flow. It does not prove that the Codex, Grok, or Pi harness runs inside the container. The dispatch guard remains in place.

## Local-model gateway fixture

`bash scripts/pi_isolated_ollama_fixture.sh` passed on the same Mac with the existing worker and proxy images, an installed Pi package mounted read-only, and the local Ollama model `qwen4-pi:175k`. A worker on a fresh Docker internal network completed a synthetic Pi prompt through an experimental gateway. The worker received no GitHub, Linear, model-provider, or Docker credentials. Direct connections to the host Ollama IP and to a public IP failed. Gateway requests to `/api/delete` and to a different model were rejected. The gateway accepts only `POST /v1/chat/completions` for its configured local model and enforces a request-size and output-token limit. `python3 scripts/ollama_worker_gateway_test.py` passed two localhost protocol tests, including rejected endpoints, models, token limits, and stripped authorization headers.

This is a fixture, not an enabled worker runner. The gateway exposes a fixed Ollama API to the container; it does not prove that all host addresses and ports are unreachable, that a compromised Docker daemon is safe, or that a worker's filesystem changes can be adopted safely. The fixture uses ephemeral Docker networks and containers; interruption or daemon failure can leave an uncertain container that must be reconciled. It does not prove cancellation of a model generation already accepted by Ollama.

## Worker Git metadata remains untrusted

A synthetic repository with `core.fsmonitor` configured to run a marker script caused a host-side `git status --porcelain` to execute that script. `FactoryCommit.preview_container!` invokes Git against the worker-controlled repository, so the existing adoption path cannot be treated as isolated merely because the worker container has stopped. Host-side tests such as `npm run qa` can also execute worker-controlled code. The container adoption and delivery entry points now fail before inspecting Git metadata or running tests. Quarantine or otherwise isolate Git inspection and test execution, bind the exact reviewed base and candidate, and verify safe cancellation and publication before removing the guards.

## Git quarantine fixture

`bash scripts/container_git_quarantine_fixture.sh` passed on the same Mac and worker image. A synthetic worker repository configured `core.fsmonitor` to run a marker script. The fixture ran Git against that repository only inside a networkless container with a read-only worker mount, an empty temporary home, and a separate synthetic output mount. The hook ran inside the container; the host marker was absent. A Git bundle produced in the container was then imported into a fresh synthetic host repository with clean Git configuration, where its candidate SHA, base ancestry, and expected diff were checked.

This is not a secure production adoption implementation. It does not establish that arbitrary worker Git objects or bundle output are safe, that all symlink and submodule cases are rejected, that the worker has stopped, or that the approved SHA remains bound through review and publication. It does not run application tests. Keep the container dispatch guard in place until those checks, isolated test execution, cancellation/reconciliation, and operator-approved publication are implemented and verified.
