defmodule Liveforge.Prompt do
  @moduledoc "Bounded, local-only composer state and transitions. No provider or file operations."
  @models [{"atlas", "Atlas"}, {"ember", "Ember"}, {"northstar", "Northstar"}]
  @samples [
    {"brief", "Project brief", "Sample text"},
    {"report", "Review report", "Sample report"}
  ]
  @text_bytes 8_000
  @text_chars 2_000
  @receipt_limit 5

  def models, do: @models
  def samples, do: @samples
  def text_limit, do: @text_chars

  def attributes(name, variant) when name in ["prompt_input", "attachments"] do
    state = %{
      text: "",
      model: "atlas",
      web_search: false,
      attachments: [],
      receipts: [],
      read_only: false,
      connected: true,
      error: nil,
      revision: 0
    }

    state =
      case variant do
        "filled" ->
          %{
            state
            | text: "Summarize the current project status.",
              attachments: ["brief"],
              web_search: true
          }

        "attachments" ->
          %{state | attachments: ["brief", "report"]}

        "readonly" ->
          %{state | read_only: true, text: "This preview is read only."}

        "disconnected" ->
          %{state | connected: false}

        _ ->
          state
      end

    %{state: state}
  end

  # Check byte size before UTF-8 and grapheme work; copy accepted substrings to detach them.
  defp bounded(value, bytes, chars) when is_binary(value) and byte_size(value) <= bytes do
    if String.valid?(value) and String.length(value) <= chars,
      do: {:ok, :binary.copy(value)},
      else: :error
  end

  defp bounded(_, _, _), do: :error

  defp known(value, choices) do
    with {:ok, value} <- bounded(value, 40, 40),
         true <- value in choices,
         do: {:ok, value},
         else: (_ -> :error)
  end

  defp model(value), do: known(value, Enum.map(@models, &elem(&1, 0)))
  defp sample(value), do: known(value, Enum.map(@samples, &elem(&1, 0)))

  defp selection(list) when is_list(list) do
    list
    |> Enum.take(10)
    |> Enum.reduce([], fn id, acc ->
      case sample(id) do
        {:ok, id} -> if id in acc, do: acc, else: acc ++ [id]
        _ -> acc
      end
    end)
  end

  defp selection(_), do: []

  defp safe_receipts(list) when is_list(list) do
    list
    |> Enum.take(@receipt_limit)
    |> Enum.flat_map(fn
      %{text: t, model: m, web_search: w, attachments: a} ->
        with {:ok, t} <- bounded(t, @text_bytes, @text_chars),
             {:ok, m} <- model(m),
             true <- is_boolean(w) do
          [%{text: t, model: m, web_search: w, attachments: selection(a)}]
        else
          _ -> []
        end

      _ ->
        []
    end)
  end

  defp safe_receipts(_), do: []

  def normalize(state) when is_map(state) do
    text =
      case bounded(Map.get(state, :text), @text_bytes, @text_chars) do
        {:ok, t} -> t
        _ -> ""
      end

    model =
      case model(Map.get(state, :model)) do
        {:ok, m} -> m
        _ -> "atlas"
      end

    revision =
      case Map.get(state, :revision) do
        n when is_integer(n) and n >= 0 and n < 1_000_000 -> n
        _ -> 0
      end

    %{
      text: text,
      model: model,
      web_search: Map.get(state, :web_search) == true,
      attachments: selection(Map.get(state, :attachments)),
      receipts: safe_receipts(Map.get(state, :receipts)),
      read_only: Map.get(state, :read_only) == true,
      connected: Map.get(state, :connected) == true,
      error:
        case Map.get(state, :error) do
          e
          when e in [
                 "Enter a prompt.",
                 "Prompt is too long or invalid.",
                 "Choose a known model.",
                 "Composer is unavailable."
               ] ->
            :binary.copy(e)

          _ ->
            nil
        end,
      revision: revision
    }
  end

  def normalize(_), do: normalize(%{})

  def transition(state, params) do
    state = normalize(state)
    if is_map(params), do: apply_event(state, params), else: state
  end

  defp apply_event(state, %{"action" => action} = params)
       when action in ["update", "submit", "add", "remove", "prefill"] do
    cond do
      state.read_only or not state.connected ->
        %{state | error: "Composer is unavailable."}

      action == "add" ->
        case sample(params["id"]) do
          {:ok, id} -> %{state | attachments: Enum.uniq(state.attachments ++ [id]), error: nil}
          _ -> state
        end

      action == "remove" ->
        case sample(params["id"]) do
          {:ok, id} ->
            %{state | attachments: Enum.reject(state.attachments, &(&1 == id)), error: nil}

          _ ->
            state
        end

      action == "prefill" ->
        case bounded(params["text"], @text_bytes, @text_chars) do
          {:ok, text} ->
            %{state | text: text, revision: rem(state.revision + 1, 1_000_000), error: nil}

          _ ->
            %{state | error: "Prompt is too long or invalid."}
        end

      true ->
        update_form(state, params, action)
    end
  end

  defp apply_event(state, _), do: state

  defp update_form(state, params, action) do
    with {:ok, text} <- bounded(params["text"], @text_bytes, @text_chars),
         {:ok, model} <- form_model(params["model"]),
         {:ok, web} <- web_value(params["web_search"]) do
      updated = %{state | text: text, model: model, web_search: web, error: nil}

      if action == "submit" do
        if String.trim(text) == "" do
          %{updated | error: "Enter a prompt."}
        else
          receipt = %{text: text, model: model, web_search: web, attachments: state.attachments}

          %{
            updated
            | text: "",
              attachments: [],
              receipts: Enum.take([receipt | state.receipts], @receipt_limit),
              revision: rem(state.revision + 1, 1_000_000)
          }
        end
      else
        updated
      end
    else
      :bad_model -> %{state | error: "Choose a known model."}
      _ -> %{state | error: "Prompt is too long or invalid."}
    end
  end

  defp form_model(value) do
    case model(value) do
      {:ok, value} -> {:ok, value}
      _ -> :bad_model
    end
  end

  defp web_value(value) when value in ["true", "on"], do: {:ok, true}
  defp web_value(value) when value in [nil, "false"], do: {:ok, false}
  defp web_value(_), do: :error
end
