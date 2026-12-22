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

## Hardening results

`run.sh`: read-only root fs, tmpfs only for `/tmp` and `.cache`,
`--cap-drop ALL`, `no-new-privileges`, `--network none`, workspace +
bare + disposable `CODEX_HOME` mounts only.

- Git layer passes under full hardening (commit + push to mounted bare,
  `--network none`).
- Codex under `--network none` fails at model transport
  (`workspace routing discovery failed`): egress allowlisting is the
  remaining gate, not a container problem. Next: allowlist proxy
  sidecar permitting only the model endpoint and assigned repo.

## Next

Build the runner around this image: per-attempt container, workspace
bind mount only, broker-injected credentials, default-deny egress.
Then retire the checkpoint mirror for container runs.
