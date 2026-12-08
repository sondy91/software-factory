defmodule Liveforge.Clarifications do
  @moduledoc "Bounded, caller-owned questionnaire state and local answer transitions."
  @max_revision 2_147_483_647
  @max_questions 12
  @max_options 20

  def attributes("questionnaire", variant) do
    state =
      normalize(%{
        id: "project-brief",
        revision: 1,
        questions: [
          %{
            id: "goal",
            type: "single",
            label: "What should the agent do next?",
            required: true,
            options: [
              %{id: "launch", label: "Implement a scoped change"},
              %{id: "improve", label: "Review and improve the proposal"},
              %{id: "explore", label: "Investigate before editing"}
            ]
          },
          %{
            id: "priorities",
            type: "multi",
            label: "Which priorities matter most?",
            required: true,
            min: 1,
            max: 2,
            options: [
              %{id: "speed", label: "Speed"},
              %{id: "quality", label: "Quality"},
              %{id: "cost", label: "Cost"}
            ]
          },
          %{
            id: "context",
            type: "text",
            label: "What constraints apply to this run?",
            required: false
          }
        ]
      })

    state =
      case variant do
        "empty" ->
          %{state | questions: []}

        "readonly" ->
          %{state | readonly: true}

        "invalid" ->
          event(state, %{
            "action" => "submit",
            "questionnaire_id" => state.id,
            "expected_revision" => "1",
            "answers" => %{}
          })

        "completed" ->
          event(state, %{
            "action" => "submit",
            "questionnaire_id" => state.id,
            "expected_revision" => "1",
            "answers" => %{
              "goal" => "launch",
              "priorities" => ["quality"],
              "context" => "Start with a focused release."
            }
          })

        _ ->
          state
      end

    %{state: state}
  end

  def attributes(_, _), do: %{}

  def normalize(input) when is_map(input) do
    questions = input |> get(:questions) |> questions()

    revision =
      case get(input, :revision) do
        n when is_integer(n) and n >= 0 and n <= @max_revision -> n
        _ -> 0
      end

    answers = sanitize_answers(questions, get(input, :answers))
    completed = get(input, :completed) == true and questions != [] and valid?(questions, answers)
    errors = if completed, do: %{}, else: normalize_errors(questions, get(input, :errors))

    %{
      id: id(get(input, :id)) || "questionnaire",
      revision: revision,
      questions: questions,
      answers: answers,
      errors: errors,
      completed: completed,
      receipt: if(completed, do: "Answers saved locally.", else: nil),
      readonly: get(input, :readonly) == true,
      disconnected: get(input, :disconnected) == true
    }
  end

  def normalize(_), do: normalize(%{})

  def event(state, params) do
    s = normalize(state)

    if s.readonly or s.disconnected or not is_map(params) or
         params["questionnaire_id"] != s.id or
         not revision?(params["expected_revision"], s.revision) do
      s
    else
      transition(s, params)
    end
  end

  defp transition(s, %{"action" => "reset"}) when s.revision < @max_revision,
    do: %{s | answers: %{}, errors: %{}, completed: false, receipt: nil, revision: s.revision + 1}

  defp transition(%{completed: true} = s, _), do: s

  defp transition(s, %{"action" => action} = params) when action in ["validate", "submit"] do
    raw = Map.get(params, "answers", %{})
    if not is_map(raw), do: s, else: process_answers(s, action, raw)
  end

  defp transition(s, _), do: s

  defp process_answers(s, action, raw) do
    case parse_answers(s.questions, raw) do
      :error ->
        s

      {:ok, answers} ->
        errors = errors(s.questions, answers)

        cond do
          action == "submit" and errors == %{} and s.questions != [] and
              s.revision < @max_revision ->
            %{
              s
              | answers: answers,
                errors: %{},
                completed: true,
                receipt: "Answers saved locally.",
                revision: s.revision + 1
            }

          true ->
            %{s | answers: answers, errors: errors}
        end
    end
  end

  defp questions(list) when is_list(list) do
    list
    |> Enum.take(@max_questions)
    |> Enum.reduce([], fn q, acc ->
      case question(q) do
        nil -> acc
        q -> if Enum.any?(acc, &(&1.id == q.id)), do: acc, else: acc ++ [q]
      end
    end)
  end

  defp questions(_), do: []

  defp question(q) when is_map(q) do
    qid = id(get(q, :id))
    label = text(get(q, :label), 300, 1200)
    type = get(q, :type)
    options = options(get(q, :options))

    if qid && label != "" && type in ["single", "multi", "text"] &&
         (type == "text" or options != []) do
      max = bounded(get(q, :max), 1, length(options), length(options))
      min = bounded(get(q, :min), 0, max, if(get(q, :required) == true, do: 1, else: 0))

      %{
        id: qid,
        label: label,
        type: :binary.copy(type),
        required: get(q, :required) == true,
        options: if(type == "text", do: [], else: options),
        min: min,
        max: max
      }
    end
  end

  defp question(_), do: nil

  defp options(list) when is_list(list) do
    list
    |> Enum.take(@max_options)
    |> Enum.reduce([], fn o, acc ->
      oid = if is_map(o), do: id(get(o, :id))
      label = if is_map(o), do: text(get(o, :label), 200, 800), else: ""

      if oid && label != "" && not Enum.any?(acc, &(&1.id == oid)),
        do: acc ++ [%{id: oid, label: label}],
        else: acc
    end)
  end

  defp options(_), do: []

  defp parse_answers(questions, raw) do
    if map_size(raw) > length(questions) or
         Enum.any?(Map.keys(raw), fn key -> not Enum.any?(questions, &(&1.id == key)) end) do
      :error
    else
      Enum.reduce_while(questions, {:ok, %{}}, fn q, {:ok, acc} ->
        value = Map.get(raw, q.id, if(q.type == "multi", do: [], else: ""))

        case answer(q, value) do
          :error -> {:halt, :error}
          v -> {:cont, {:ok, Map.put(acc, q.id, v)}}
        end
      end)
    end
  end

  defp answer(%{type: "text"}, v) when is_binary(v) and byte_size(v) <= 4000 do
    if String.valid?(v) and String.length(v) <= 1000, do: :binary.copy(v), else: :error
  end

  defp answer(%{type: "single"} = q, v) when is_binary(v) and byte_size(v) <= 80 do
    if v == "" or Enum.any?(q.options, &(&1.id == v)), do: :binary.copy(v), else: :error
  end

  defp answer(%{type: "multi"} = q, v) when is_list(v) do
    values = Enum.take(v, @max_options + 1)

    if length(values) <= @max_options and length(values) == length(Enum.uniq(values)) and
         Enum.all?(values, fn x ->
           is_binary(x) and byte_size(x) <= 80 and Enum.any?(q.options, &(&1.id == x))
         end),
       do: Enum.map(values, &:binary.copy/1),
       else: :error
  end

  defp answer(_, _), do: :error

  defp sanitize_answers(qs, raw) when is_map(raw) do
    Enum.reduce(qs, %{}, fn q, acc ->
      case if(Map.has_key?(raw, q.id), do: answer(q, Map.get(raw, q.id)), else: :error) do
        :error -> acc
        v -> Map.put(acc, q.id, v)
      end
    end)
  end

  defp sanitize_answers(_, _), do: %{}
  defp valid?(qs, answers), do: errors(qs, answers) == %{}

  defp errors(qs, answers) do
    Enum.reduce(qs, %{}, fn q, acc ->
      v = Map.get(answers, q.id, if(q.type == "multi", do: [], else: ""))

      error =
        cond do
          q.type == "multi" and length(v) < max(q.min, if(q.required, do: 1, else: 0)) ->
            "Select at least #{max(q.min, if(q.required, do: 1, else: 0))}."

          q.type == "multi" and length(v) > q.max ->
            "Select no more than #{q.max}."

          q.required and q.type != "multi" and String.trim(v) == "" ->
            "This field is required."

          true ->
            nil
        end

      if error, do: Map.put(acc, q.id, error), else: acc
    end)
  end

  defp normalize_errors(qs, raw) when is_map(raw),
    do:
      Enum.reduce(qs, %{}, fn q, acc ->
        case text(Map.get(raw, q.id), 200, 800) do
          "" -> acc
          value -> Map.put(acc, q.id, value)
        end
      end)

  defp normalize_errors(_, _), do: %{}
  defp revision?(v, n) when is_binary(v), do: v == Integer.to_string(n)
  defp revision?(v, n) when is_integer(v), do: v == n
  defp revision?(_, _), do: false
  defp bounded(n, low, high, _) when is_integer(n) and n >= low and n <= high, do: n
  defp bounded(_, _, _, default), do: default
  defp get(m, k), do: Map.get(m, k, Map.get(m, Atom.to_string(k)))

  defp id(v) when is_binary(v) and byte_size(v) in 1..80 do
    if String.valid?(v) and Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/, v),
      do: :binary.copy(v),
      else: nil
  end

  defp id(_), do: nil

  defp text(v, max, bytes) when is_binary(v) and byte_size(v) <= bytes do
    if String.valid?(v), do: v |> String.slice(0, max) |> :binary.copy(), else: ""
  end

  defp text(_, _, _), do: ""
end
