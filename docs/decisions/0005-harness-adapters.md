# ADR 0005: harness adapters and a default Codex home

Date: 2026-12-21; revised 2026-12-30

Status: partly implemented. The default Codex home (decision 1) and
label-selected local models behind Codex (decision 7) are in place.
Grok is implemented as a second harness ([ADR 0009](0009-grok-adapter.md)).
The pi and Hermes adapters remain proposed.

## Context

The factory currently runs one harness: Codex, launched by pinned
upstream Symphony through `codex app-server` and, for continuations,
the `codex` CLI directly. `CODEX_HOME` is Codex's own state directory
(authentication, configuration, sessions, skills); its upstream
default is `~/.codex`. The factory required an explicitly set,
dedicated `CODEX_HOME` at every entry point, which made first setup
depend on remembering an undocumented convention.

Other harnesses are plausible later: pi (RPC-style session protocol)
and Hermes (agent runtime). Each differs in launch, sandboxing,
session lifecycle, and event reporting. Upstream Symphony is
Codex-only, so a second harness cannot be added by configuration
alone.

## Decisions

1. **Default Codex home, still overridable.** When `CODEX_HOME` is
   unset or empty, entry points default to
   `~/.software-factory/codex`. An explicitly set absolute
   `CODEX_HOME` always wins. The default directory must exist and be
   authenticated before dispatch; the factory never creates or
   authenticates it silently. The personal default `~/.codex` is
   never used: a dedicated home keeps worker authentication,
   configuration, MCP servers, and skills separate from interactive
   use. The LaunchAgent service keeps `codex_home` as an explicit
   `service.json` setting, since the service is configured once.
2. **One harness per dispatch.** A run records which harness executed
   it. Harness selection is an operator/controller decision made at
   dispatch, never a worker choice.
3. **Harness adapters, not a universal agent API.** Introduce a
   narrow adapter boundary around the operations the factory actually
   needs: launch in an isolated workspace, apply sandbox/network
   policy, stream or collect events, stop the session, and produce the
   bounded worker report. Preserve harness-native events and
   capabilities instead of normalizing them away (see ADR 0001,
   decision 4).
4. **Dedicated profile per harness.** Every harness gets its own
   dedicated home/profile under `~/.software-factory/` (for
   example `codex/`, `pi/`), authenticated by the operator, never the
   personal default. Adapters must refuse a missing or non-dedicated
   profile the same way Codex does today.
5. **Hermes is operator-side for now.** Hermes is an interactive
   agent runtime, not a headless worker session protocol. It remains
   a tool for operators (including this work), not a dispatch
   harness, until a headless, sandboxable invocation mode with a
   report contract exists. Pi was the first candidate for a second
   worker harness. Grok took that place after a probe of its launch,
   sandbox, and report collection on macOS.
6. **No automatic fallback between harnesses, except for usage.** A
   failed Codex run is reconciled, not silently retried on pi or
   Hermes. Harness choice is part of the run record and evidence. The
   one exception is [ADR 0008](0008-local-fallback.md): when a cloud
   harness is out of usage, the controller moves work to one
   configured local model and records why.
7. **Local models are providers behind Codex.** A single `model-`
   label on a Linear issue selects an installed Ollama model mapped in
   `~/.software-factory/models.json`. No label means hosted Codex,
   or Grok when `"default"` selects it. `model-grok` and
   `model-codex` are reserved for those harnesses.
   Each local run gets its own `CODEX_HOME` inside the run folder,
   with a loopback provider and no hosted credentials. `run.json`
   records the label, provider, and model. An unknown or conflicting
   label or an unavailable local model leaves the issue queued, and
   the factory never substitutes another model for a local one.
   Hosted Codex reviews by default. An optional local or Grok
   reviewer must pass a trial first. An optional `"codex"` block pins
   the hosted worker `"model"` and `"reviewer"`. The launcher stops a
   run that starts on another model, and `run.json` records the choice.

## Alternatives

| Alternative                   | Benefit                     | Reason to defer or revisit                                                                                         |
| ----------------------------- | --------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| Accept `~/.codex` as default  | Zero setup                  | Mixes personal auth, MCP servers, and skills into worker runs; removes the isolation the dedicated home exists for |
| Support all harnesses at once | Broad coverage              | Each adapter is a distinct protocol and sandbox problem; Codex evidence does not transfer to pi or Hermes          |
| Universal agent API           | One code path               | Forces the least-common-denominator and discards harness-native capabilities before any adapter exists             |
| Hermes as worker harness now  | Reuses an installed runtime | No headless session/report contract or sandbox boundary has been demonstrated for dispatch                         |

## Consequences

- First-time setup needs only `LINEAR_API_KEY` and an authenticated
  `~/.software-factory/codex`; the env var remains an override.
- Adding pi is a spike plus an adapter, not a flag flip. It reuses
  the existing eligibility, claim, snapshot, commit, and publish
  gates, which are harness-agnostic.
- Local models and [MTPLX handoffs](../LOCAL-HANDOFF.md) stay on the
  Codex path: they are providers behind Codex, not separate harnesses.
- `scripts/factory_models.exs` implements decision 7. The Symphony
  patch is unchanged because Symphony reads the model from the run's
  Codex configuration.
