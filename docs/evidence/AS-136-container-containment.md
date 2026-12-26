# AS-136: container dispatch containment

The verified starting revision is `bca5bc0ef9e70f1fd40b7b86ad91c5b4e1d3c910` (PR #51). Container dispatch remains disabled at both the coordinator and shell entry points. This is containment, not proof of isolation or a completed replacement.

The worker was given the broker directory containing the GitHub token and SSH private key. Its prompt also allowed broker push and draft creation without the operator approving a publication plan. The broker pushed workspace `HEAD` but returned the request's SHA without comparing them. A worker-controlled Git workspace also makes mounting secrets only into the broker insufficient as a complete fix.

Before re-enabling, prove worker credential and filesystem isolation, egress and cancellation, exact candidate and base binding, and explicit operator approval of publication with disposable fixtures. Reconcile any uncertain prior runs and credentials separately. Do not run the disabled path against a real issue.

Verification in a disposable checkout on macOS: `elixir scripts/factory_run_test.exs` passed 27 tests, including rejection at both entry points before worker launch. `npm run qa` and `pre-commit run --all-files` passed on the unmodified starting revision. `npm run qa:elixir` on that revision failed two service cleanup tests (157 of 159 passed) under the execution sandbox; the cause is not established. The local toolchain was Elixir 1.20.5 / OTP 29, not the documented 1.19.5 / OTP 28.5. These tests do not prove Docker isolation or cancellation.

## Synthetic container fixture

On macOS 27.3 (arm64), Docker CLI 29.10.0, run `bash scripts/container_isolation_fixture.sh` with Docker access. On the local image `factory-worker-spike:1` (`sha256:216792844093cdacdccaf5815aa8c0e110d0df8e674b4323c38dd132e186c26a`), it passed on 2026-12-26. The fixture mounted only a disposable writable workspace, used a read-only root, dropped capabilities, disabled networking, and did not pass host credentials or the Docker socket. It checked that a synthetic secret was not inherited, workspace writes worked, a root filesystem write failed, and an outbound connection failed. It then removed the running container and checked that it no longer existed.

This is a synthetic Docker test, not a production dispatch or a test of model-provider connectivity, host-file secrecy in general, broker behavior, Docker daemon compromise, cancellation under controller failure, or the final candidate publication flow. It does not prove that the Codex, Grok, or Pi harness runs inside the container. The dispatch guard remains in place.
