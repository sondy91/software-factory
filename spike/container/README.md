# Container worker spike

Validated 2026-12-22 on macOS via OrbStack Docker 29.8.2.

## Result

Codex 0.179.0 in the spike image, `--sandbox danger-full-access`,
committed (`fix: update f value`) and pushed `HEAD:main` to a mounted
bare remote. The same prompt under host `workspace-write` fails at
`git add` (`.git` protected by the sandbox).

## Image

`Dockerfile`: `node:24-bookworm-slim` + git, rsync, `@openai/codex`.
No secrets in the image or build args. Non-root `worker` user.
Spike runs used `--cap-drop ALL --security-opt no-new-privileges`;
read-only root fs was verified for `codex --version` only.

## Not yet proven

- Egress allowlist (spike used default bridge network; Codex cloud
  auth was mounted from a disposable copy of the host `CODEX_HOME`).
- Per-run scoped push credential via broker (ADR 0002, ADR 0006).
- Model endpoint inside the container (local mtplx was stopped).
- Full factory dispatch through a container runner.

## Next

Build the runner around this image: per-attempt container, workspace
bind mount only, broker-injected credentials, default-deny egress.
Then retire the checkpoint mirror for container runs.
