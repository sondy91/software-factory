# Streaming response

`LiveforgeWeb.ResponseComponents.streaming_response/1` displays bounded, escaped plain text, its status and sequence cursor. It does not parse Markdown or execute HTML. Pass an `id`, a `ResponseState` map, and optionally `on_action` and `interactive`. The controls emit the configured LiveView event with an `action` value. Their caller owns event handling.

`ResponseState` accepts only the next sequence in the current epoch and run ID, ignores duplicates, rejects gaps and stale events, and bounds fragment bytes, retained bytes and chunk count. Complete, cancelled and failed states retain partial text. Reset creates a fresh epoch and clears the response.

`ResponseDemo` is a single supervised, node-local, non-durable simulation. `snapshot/0` reads its current bounded state; `act/1` accepts start, pause, resume and reset. Subscribe to `topic/0` through `Liveforge.PubSub`. Broadcasts of `{:response_updated, epoch, cursor}` are invalidation notices: fetch the latest `snapshot/0` when handling one, since queued messages can be older than the current state. A process restart clears the demo. The simulator has finite fixed fragments and does not call a provider or execute work. Static fixtures should remain separate from the shared live snapshot.
