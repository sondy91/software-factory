defmodule Liveforge.Turns do
  @moduledoc "Bounded, caller-owned conversation demo state and pure transitions."
  @limit 50
  def attributes(kind, variant) when kind in ["checkpoint", "suggestions"] do
    state = %{
      turns: [
        %{id: "turn-1", text: "Plan the change"},
        %{id: "turn-2", text: "Review the proposal"},
        %{id: "turn-3", text: "Add tests"}
      ],
      checkpoints: [%{id: "checkpoint-1", turn_id: "turn-2", label: "Proposal reviewed"}],
      suggestions: [
        %{id: "suggestion-1", text: "Summarize the changes", disabled: false},
        %{id: "suggestion-2", text: "Suggest next steps", disabled: false},
        %{id: "suggestion-3", text: "Explain the tradeoffs", disabled: false}
      ],
      revision: 1,
      pending: nil,
      receipt: nil,
      selected_suggestion: nil,
      readonly: false,
      disconnected: false
    }

    state =
      case {kind, variant} do
        {"checkpoint", "empty"} ->
          %{state | checkpoints: []}

        {"checkpoint", "readonly"} ->
          %{state | readonly: true}

        {"checkpoint", "restored"} ->
          state
          |> checkpoint_event(%{
            "action" => "review",
            "id" => "checkpoint-1",
            "expected_revision" => "1"
          })
          |> checkpoint_event(%{
            "action" => "confirm",
            "id" => "checkpoint-1",
            "expected_revision" => "1"
          })

        {"suggestions", "empty"} ->
          %{state | suggestions: []}

        {"suggestions", "disabled"} ->
          %{state | suggestions: Enum.map(state.suggestions, &Map.put(&1, :disabled, true))}

        _ ->
          state
      end

    %{state: state}
  end

  def attributes(_, _), do: %{}

  def normalize(state) when is_map(state) do
    turns =
      entries(get(state, :turns), fn m ->
        %{id: copy(get(m, :id)), text: text(get(m, :text), 500)}
      end)

    checkpoints =
      entries(get(state, :checkpoints), fn m ->
        %{id: copy(get(m, :id)), turn_id: id(get(m, :turn_id)), label: text(get(m, :label), 120)}
      end)
      |> Enum.filter(fn c -> Enum.any?(turns, &(&1.id == c.turn_id)) end)

    suggestions =
      entries(get(state, :suggestions), fn m ->
        %{
          id: copy(get(m, :id)),
          text: text(get(m, :text), 500),
          disabled: get(m, :disabled) == true
        }
      end)
      |> Enum.reject(&(&1.text == ""))

    revision =
      case get(state, :revision) do
        n when is_integer(n) and n >= 0 and n <= 2_147_483_647 -> n
        _ -> 0
      end

    pending =
      case get(state, :pending) do
        p when is_map(p) ->
          pid = id(get(p, :id))

          if get(p, :revision) == revision and Enum.any?(checkpoints, &(&1.id == pid)),
            do: %{id: pid, revision: revision},
            else: nil

        _ ->
          nil
      end

    selected = text(get(state, :selected_suggestion), 500)

    %{
      turns: turns,
      checkpoints: checkpoints,
      suggestions: suggestions,
      revision: revision,
      pending: pending,
      receipt: optional_text(get(state, :receipt), 200),
      selected_suggestion: if(selected == "", do: nil, else: selected),
      readonly: get(state, :readonly) == true,
      disconnected: get(state, :disconnected) == true
    }
  end

  def normalize(_), do: normalize(%{})

  def checkpoint_event(state, params) do
    s = normalize(state)
    if s.readonly or s.disconnected, do: s, else: checkpoint_action(s, params)
  end

  defp checkpoint_action(s, %{"action" => "cancel"}), do: %{s | pending: nil}

  defp checkpoint_action(s, %{"action" => "review", "id" => id, "expected_revision" => rev}) do
    if revision?(rev, s.revision) and Enum.any?(s.checkpoints, &(&1.id == id)),
      do: %{s | pending: %{id: copy(id), revision: s.revision}, receipt: nil},
      else: s
  end

  defp checkpoint_action(s, %{"action" => "confirm", "id" => id, "expected_revision" => rev}) do
    checkpoint = Enum.find(s.checkpoints, &(&1.id == id))

    if checkpoint && s.revision < 2_147_483_647 && revision?(rev, s.revision) &&
         s.pending == %{id: id, revision: s.revision} do
      index = Enum.find_index(s.turns, &(&1.id == checkpoint.turn_id))
      turns = Enum.take(s.turns, index + 1)

      checkpoints =
        Enum.filter(s.checkpoints, fn c -> Enum.any?(turns, &(&1.id == c.turn_id)) end)

      %{
        s
        | turns: turns,
          checkpoints: checkpoints,
          revision: s.revision + 1,
          pending: nil,
          receipt: "Restored to #{checkpoint.label}."
      }
    else
      s
    end
  end

  defp checkpoint_action(s, _), do: s

  def suggestion_event(state, %{"action" => "select", "id" => id}) do
    s = normalize(state)
    suggestion = Enum.find(s.suggestions, &(&1.id == id and not &1.disabled))

    if not s.readonly and not s.disconnected and suggestion,
      do: %{s | selected_suggestion: copy(suggestion.text)},
      else: s
  end

  def suggestion_event(state, _), do: normalize(state)
  def clear_receipt(state), do: %{normalize(state) | receipt: nil}

  def checkpoint_counts(state, checkpoint) do
    index = Enum.find_index(state.turns, &(&1.id == checkpoint.turn_id))
    {index + 1, length(state.turns) - index - 1}
  end

  defp revision?(value, revision) when is_binary(value), do: value == Integer.to_string(revision)
  defp revision?(value, revision) when is_integer(value), do: value == revision
  defp revision?(_, _), do: false

  defp entries(value, fun) when is_list(value),
    do:
      value
      |> Enum.take(@limit)
      |> Enum.filter(&(is_map(&1) and id(get(&1, :id)) != nil))
      |> Enum.uniq_by(&get(&1, :id))
      |> Enum.map(fun)

  defp entries(_, _), do: []
  defp get(m, key), do: Map.get(m, key, Map.get(m, Atom.to_string(key)))

  defp id(v) when is_binary(v) and byte_size(v) in 1..80 do
    if String.valid?(v) and Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/, v),
      do: copy(v),
      else: nil
  end

  defp id(_), do: nil

  defp text(v, max) when is_binary(v) and byte_size(v) <= 2000 do
    if String.valid?(v), do: v |> String.slice(0, max) |> copy(), else: ""
  end

  defp text(_, _), do: ""

  defp optional_text(v, max) do
    case text(v, max) do
      "" -> nil
      value -> value
    end
  end

  defp copy(v), do: :binary.copy(v)
end
