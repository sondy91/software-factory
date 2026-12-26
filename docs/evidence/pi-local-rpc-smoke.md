# Pi local RPC smoke

On 2026-12-26, Pi 1.10.0 sent a synthetic prompt through its native JSONL RPC interface to Ollama's local `qwen4-pi:175k` model. The smoke used an empty temporary Pi profile, a local-only model configuration, a minimal environment without API credentials, no tools, no MCP, no extensions, and no saved session. It verified prompt acceptance, the assistant's exact response, and `agent_settled`. An unavailable-model probe using `--model factory-nonexistent-fixture --timeout 8` exited 1 without reporting a pass.

Run with Ollama already available on `127.0.0.1:11434` and the specified model installed:

```sh
python3 scripts/pi_local_rpc_smoke.py --model qwen4-pi:175k
```

The script creates and removes its own temporary profile. The string `ollama` in its configuration is a placeholder required by Pi for this unauthenticated local endpoint; it is not a credential. It does not use the personal Pi profile or cloud model providers.

This is a host-side protocol and local inference smoke. It is not a production adapter, a container-isolation test, a cancellation/recovery proof, or an end-to-end Factory run. Pi must not be marked supported for dispatch on this evidence. Container dispatch remains disabled until its security and approval gates are proven.
