defmodule LiveforgeWeb.ObservationComponents do
  @moduledoc "Read-only local session observation components."
  use Phoenix.Component

  @doc "Normalizes and detaches at most 200 conversation envelopes."
  def normalize_messages(messages) when is_list(messages) do
    messages
    |> Enum.take(200)
    |> Enum.reduce({[], MapSet.new()}, fn item, {acc, ids} ->
      case normalize_message(item) do
        %{id: id} = message ->
          if MapSet.member?(ids, id), do: {acc, ids}, else: {[message | acc], MapSet.put(ids, id)}

        _ ->
          {acc, ids}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  def normalize_messages(_), do: []

  defp normalize_message(%{
         id: id,
         seq: seq,
         role: role,
         text: text,
         time: time,
         session_id: session,
         run_id: run,
         attempt_id: attempt
       }) do
    if valid_id?(id) and is_integer(seq) and seq >= 0 and role in ["operator", "agent"] and
         valid_text?(text) and valid_small?(time) and valid_small?(session) and valid_small?(run) and
         valid_small?(attempt) do
      %{
        id: :binary.copy(id),
        seq: seq,
        role: :binary.copy(role),
        text: bounded_text(text),
        time: :binary.copy(time),
        session_id: :binary.copy(session),
        run_id: :binary.copy(run),
        attempt_id: :binary.copy(attempt)
      }
    end
  end

  defp normalize_message(_), do: nil

  defp valid_id?(value),
    do:
      is_binary(value) and byte_size(value) in 1..128 and String.valid?(value) and
        Regex.match?(~r/\A[a-zA-Z0-9_-]+\z/, value)

  defp valid_small?(value),
    do: is_binary(value) and byte_size(value) <= 128 and String.valid?(value)

  defp valid_text?(value), do: is_binary(value) and String.valid?(value)
  defp bounded_text(text) when byte_size(text) <= 8192, do: :binary.copy(text)
  defp bounded_text(text), do: text |> binary_part(0, 8192) |> trim_utf8() |> :binary.copy()

  defp trim_utf8(text) do
    if String.valid?(text), do: text, else: trim_utf8(binary_part(text, 0, byte_size(text) - 1))
  end

  attr(:id, :string, required: true)
  attr(:messages, :list, default: [])
  attr(:selected_id, :string, default: nil)
  attr(:on_select, :string, default: "observe_select")
  attr(:context_token, :string, default: nil)

  slot(:actions)

  def session_conversation(assigns) do
    assigns = assign(assigns, :messages, normalize_messages(assigns.messages))

    ~H"""
    <section id={@id} class="card observation-conversation" aria-label="Session conversation">
      <div class="section-head"><div><h3>Conversation</h3><p class="muted">Read-only session messages</p></div></div>
      <p :if={@messages == []} class="muted observation-empty">No conversation messages yet.</p>
      <ol :if={@messages != []} class="observation-messages">
        <li :for={{message, index} <- Enum.with_index(@messages)} id={"#{@id}-message-#{index}"}>
          <button type="button" class="observation-message" phx-click={@on_select} phx-value-event-id={message.id} phx-value-context-token={@context_token} aria-pressed={to_string(@selected_id == message.id)}>
            <span class="observation-message-meta"><strong>{if message.role == "operator", do: "Operator", else: "Agent"}</strong><time>{message.time}</time></span>
            <span class="observation-message-text">{message.text}</span>
          </button>
          <div :if={@actions != []} class="observation-message-actions">{render_slot(@actions, message)}</div>
        </li>
      </ol>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:session_id, :string, required: true)
  attr(:run_id, :string, required: true)
  attr(:attempt_id, :string, required: true)
  attr(:visible_count, :integer, required: true)
  attr(:total_count, :integer, required: true)
  attr(:cursor, :integer, required: true)
  attr(:playing, :boolean, default: false)
  attr(:on_action, :string, default: "observe_action")
  attr(:context_token, :string, default: nil)

  def observation_summary(assigns) do
    assigns = assign(assigns, :complete, assigns.cursor >= assigns.total_count)

    ~H"""
    <section id={@id} class="card observation-summary" aria-label="Replay status">
      <div><strong>Local fixture replay · no agent connected</strong><p class="muted">Session {@session_id} · Run {@run_id} · Attempt {@attempt_id}</p><p class="muted">{@visible_count} of {@total_count} events visible · cursor {@cursor}</p></div>
      <div class="observation-actions" aria-label="Replay controls">
        <button type="button" phx-click={@on_action} phx-value-action={if @playing, do: "pause", else: "play"} phx-value-context-token={@context_token} disabled={@complete}>{if @playing, do: "Pause", else: "Play"}</button>
        <button type="button" phx-click={@on_action} phx-value-action="step" phx-value-context-token={@context_token} disabled={@complete}>Step</button>
        <button type="button" phx-click={@on_action} phx-value-action="reset" phx-value-context-token={@context_token}>Reset</button>
      </div>
    </section>
    """
  end
end
