defmodule Liveforge.FollowupDraft do
  @moduledoc "Source-bound local follow-up drafts. No harness or provider actions."
  alias Liveforge.{MessageActions, Prompt}
  @max_revision 2_147_483_647

  def initial do
    %{
      prompt: Prompt.attributes("prompt_input", "default").state,
      source: nil,
      pending: nil,
      source_revision: 0,
      receipts: [],
      notice: nil
    }
  end

  def prepare(state, message, revision) do
    with true <- current?(state, revision),
         message when not is_nil(message) <- MessageActions.normalize(message) do
      if String.trim(state.prompt.text) == "",
        do: install(state, message),
        else: %{
          state
          | pending: message,
            source_revision: state.source_revision + 1,
            notice: "A draft is already open. Replace it or keep it."
        }
    else
      _ -> state
    end
  end

  def decide(state, params) when is_map(params) do
    if (current?(state, params["source_revision"]) and state.pending) &&
         params["event_id"] == state.pending.id do
      case params["action"] do
        "replace" ->
          install(state, state.pending)

        "keep" ->
          %{
            state
            | pending: nil,
              source_revision: state.source_revision + 1,
              notice: "Current draft kept."
          }

        _ ->
          state
      end
    else
      state
    end
  end

  def decide(state, _), do: state

  def form(state, action, params)
      when action in ~w(update submit add remove) and is_map(params) do
    if state.source && current?(state, params["source_revision"]) do
      next = Prompt.transition(state.prompt, Map.put(params, "action", action))

      if action == "submit" and next.error == nil and next.revision != state.prompt.revision do
        receipt = %{
          source: state.source,
          text: hd(next.receipts).text,
          model: hd(next.receipts).model,
          attachments: hd(next.receipts).attachments,
          web_search: hd(next.receipts).web_search
        }

        %{
          state
          | prompt: %{next | receipts: []},
            receipts: Enum.take([receipt | state.receipts], 5),
            pending: nil,
            source_revision: state.source_revision + 1,
            notice: "Follow-up preview saved locally. No instruction was sent."
        }
      else
        %{state | prompt: next}
      end
    else
      state
    end
  end

  def form(state, _, _), do: state

  defp current?(state, revision),
    do:
      state.prompt.connected == true and state.prompt.read_only == false and
        state.source_revision < @max_revision and
        revision == Integer.to_string(state.source_revision)

  defp valid_prefix(value) do
    if String.valid?(value),
      do: value,
      else: valid_prefix(binary_part(value, 0, byte_size(value) - 1))
  end

  defp install(state, message) do
    # The canonical message is bounded before grapheme work, and the preview is small.
    excerpt =
      message.text
      |> binary_part(0, min(byte_size(message.text), 3000))
      |> valid_prefix()
      |> String.slice(0, 900)
      |> :binary.copy()

    prompt =
      Prompt.transition(state.prompt, %{
        "action" => "prefill",
        "text" => "Follow up on #{message.id}:\n\n" <> excerpt
      })

    %{
      state
      | prompt: prompt,
        source: Map.take(message, [:id, :session_id, :run_id, :attempt_id, :role, :time]),
        pending: nil,
        source_revision: state.source_revision + 1,
        notice: "Draft prepared from the selected message. Review it before saving the preview."
    }
  end
end
