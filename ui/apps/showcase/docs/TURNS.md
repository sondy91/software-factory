# Conversation checkpoints and suggestions

`LiveforgeWeb.TurnComponents.checkpoint/1` and `suggestions/1` render caller-owned state. Pass a unique `id` and `state`; override `on_event` to route events. Import `assets/styles/turns.css` in the host stylesheet. Sample states are available from `Liveforge.Turns.attributes/2`.

Handle checkpoint events with `Liveforge.Turns.checkpoint_event/2` and assign the returned state. Review records the checkpoint and expected revision; confirm succeeds only when both still match. The host must increment `revision` whenever it changes conversation turns or checkpoints. Restore only trims the supplied demo turn list and checkpoints after the selected turn; it does not restore files, Git, or execute commands. Treat the receipt as a one-shot message and call `clear_receipt/1` after presenting it. Read-only or disconnected state blocks transitions on the server as well as controls in the UI.

Handle suggestion events with `Liveforge.Turns.suggestion_event/2`. The resulting `selected_suggestion` is text suitable for prefilling a composer; choosing it does not submit or execute it. The host owns persistence and authoritative state, and should use these pure functions against its current server state rather than trust state received from a client. Lists, identifiers and text are bounded and normalized.

Concepts inspired by shadcn/ui AI Elements checkpoint and suggestion documentation; these are original HEEx implementations.
