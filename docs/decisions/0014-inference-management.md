# ADR 0014: Controller-managed Ollama and MTPLX inference

Date: 2026-12-31

Status: accepted. Implemented in `scripts/factory_inference.exs`
(`FactoryInference`), wired into `scripts/factory_models.exs` and the
`factory inference` commands in `scripts/factory_cli.exs`.

## Context

Local models already ran behind Codex, but preparation was scattered:
`FactoryModels` hard-coded the Ollama loopback address, `LocalHandoff`
hard-coded the MTPLX port and its own loaded-model checks, and nothing
tracked who was using a loaded model. A worker, however, must not
prepare inference: sandboxed workers keep shell networking disabled,
and only the trusted controller should decide which endpoint and
installed model a run may use.

## Decisions

1. **One controller-side interface.** `FactoryInference` provides
   `discover/2`, `health/2`, `prepare/4` (load-or-reuse), `ready/3`,
   `release/3`, and `unload/3` for both `ollama` and `mtplx`, plus
   `probe/3` and `verify/3` for tool-capable evidence. Harness,
   execution host, and inference endpoint are selected independently:
   a Codex run may point at either provider through its recorded
   endpoint, and the harness never chooses the provider.
2. **Configured loopback endpoints and installed models only.**
   Endpoints come from the optional `"inference"` block in
   `models.json` (defaults `http://127.0.0.1:11434` and
   `http://127.0.0.1:8000`). Non-loopback, non-HTTP, or credentialed
   URLs are rejected, and `prepare` refuses models that discovery does
   not list as installed. Ollama cloud models stay refused.
3. **Ownership and active users.** Leases are refcounted in
   `inference-leases.json` under the factory state root. Only the
   owning run releases its lease. The last release unloads a model
   only when this controller cold-loaded it and no active user
   remains; models already loaded or held by others stay warm, and no
   service is ever stopped, restarted, or deleted. MTPLX has no unload
   operation, so release there only drops the lease.
4. **Reconcile before retry.** A load that times out or errors is
   reconciled against the loaded-model listing (`/api/ps` for Ollama)
   before any retry; if the model landed, the lease records it. A
   failed prepare or probe mutates no lease and touches no checkpoint,
   so a warm model and every checkpoint survive for a retry.
5. **Evidence per backend.** `factory inference verify PROVIDER MODEL`
   runs discovery, cold start, a forced tool call, reuse, readiness,
   and release against one provider at a time and reports the observed
   provider and model. The automated tests use fake transports for
   both backends, including cold start, reuse, load timeouts,
   unavailable endpoints, and in-use unload refusal. Live evidence
   still needs a Mac with Ollama and MTPLX actually running.

## Consequences

- Dispatch labels still select Ollama models through Codex; MTPLX
  remains an approved handoff path, but both now share endpoint
  validation and readiness evidence instead of separate probes.
- The lease registry assumes a single controller, matching the rest
  of the factory; concurrent controllers need fencing before they
  share it.
- `factory inference status` is read-only; `check` reports loaded
  state; `verify` is the only command that loads or unloads.
