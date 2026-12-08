defmodule Liveforge.Verification do
  @moduledoc "Bounded, caller-reported verification results; performs no checks."
  @limit 30
  @text_input_limit 8_192
  @statuses [:passed, :failed, :running, :pending, :skipped, :unknown]
  @kinds [:format, :test, :build, :security, :review]

  @doc "Normalize a snapshot and calculate a conservative summary."
  def normalize(data) when is_map(data) do
    {required_ids, required_invalid} = ids(Map.get(data, :required_ids, []))
    {checks, checks_invalid} = checks(Map.get(data, :checks, []))
    required = Enum.uniq(required_ids ++ for(c <- checks, c.required, do: c.id))
    missing = Enum.reject(required, fn id -> Enum.any?(checks, &(&1.id == id)) end)
    required_checks = Enum.filter(checks, &(&1.id in required))
    invalid = required_invalid or checks_invalid

    status =
      cond do
        Enum.any?(required_checks, &(&1.status == :failed)) ->
          :blocked

        Enum.any?(required_checks, &(&1.status in [:running, :pending])) ->
          :checking

        invalid or required == [] or missing != [] or
            Enum.any?(required_checks, &(&1.status != :passed)) ->
          :incomplete

        true ->
          :passed
      end

    %{checks: checks, required_ids: required, missing: missing, invalid: invalid, status: status}
  end

  def normalize(_), do: normalize(%{checks: nil})

  defp ids(list) when is_list(list) do
    candidates = Enum.take(list, @limit + 1)
    valid = Enum.filter(candidates, &valid_id?/1)

    {valid |> Enum.take(@limit) |> Enum.uniq() |> Enum.map(&:binary.copy/1),
     length(candidates) > @limit or length(valid) != length(candidates) or
       length(Enum.uniq(valid)) != length(valid)}
  end

  defp ids(_), do: {[], true}

  defp checks(list) when is_list(list) do
    candidates = Enum.take(list, @limit + 1)

    {items, invalid, _seen} =
      Enum.reduce(Enum.take(candidates, @limit), {[], false, MapSet.new()}, fn item,
                                                                               {acc, bad, seen} ->
        id = if is_map(item), do: Map.get(item, :id), else: nil

        if valid_id?(id) and not MapSet.member?(seen, id) do
          id = :binary.copy(id)
          required = Map.get(item, :required, false)
          status = Map.get(item, :status)
          kind = Map.get(item, :kind)

          normalized = %{
            id: id,
            name: text(Map.get(item, :name), 120, 480, "Check"),
            kind: if(kind in @kinds, do: kind, else: :other),
            required: required == true,
            status: if(status in @statuses, do: status, else: :unknown),
            timing: text(Map.get(item, :timing), 80, 320, ""),
            details: text(Map.get(item, :details), 1000, 4000, "")
          }

          {[normalized | acc], bad or required not in [true, false], MapSet.put(seen, id)}
        else
          {acc, true, seen}
        end
      end)

    {Enum.reverse(items), invalid or length(candidates) > @limit}
  end

  defp checks(_), do: {[], true}

  defp valid_id?(id) when is_binary(id),
    do:
      byte_size(id) > 0 and byte_size(id) <= 80 and String.valid?(id) and String.trim(id) != "" and
        String.length(id) <= 80

  defp valid_id?(_), do: false

  defp text(value, graphemes, bytes, fallback) when is_binary(value) do
    if byte_size(value) <= @text_input_limit and String.valid?(value) do
      value
      |> binary_part(0, min(byte_size(value), bytes))
      |> valid_prefix()
      |> String.graphemes()
      |> Enum.reduce_while({[], 0, 0}, fn g, {acc, n, size} ->
        if n < graphemes and size + byte_size(g) <= bytes,
          do: {:cont, {[g | acc], n + 1, size + byte_size(g)}},
          else: {:halt, {acc, n, size}}
      end)
      |> elem(0)
      |> Enum.reverse()
      |> IO.iodata_to_binary()
    else
      fallback
    end
  end

  defp text(_, _, _, fallback), do: fallback

  defp valid_prefix(value) do
    if String.valid?(value),
      do: value,
      else: valid_prefix(binary_part(value, 0, byte_size(value) - 1))
  end

  def fixture("verification_checks", variant) do
    checks = [
      %{
        id: "format",
        kind: :format,
        name: "Formatting",
        required: true,
        status: :passed,
        timing: "12 sec",
        details: "Formatting check completed."
      },
      %{
        id: "test",
        kind: :test,
        name: "Test suite",
        required: true,
        status: :passed,
        timing: "2 min 14 sec",
        details: "Unit and integration tests completed."
      },
      %{
        id: "build",
        kind: :build,
        name: "Build",
        required: true,
        status: :passed,
        timing: "48 sec",
        details: "Build completed."
      },
      %{
        id: "security",
        kind: :security,
        name: "Security scan",
        required: false,
        status: :pending,
        timing: "Waiting",
        details: "Advisory scan is queued."
      },
      %{
        id: "review",
        kind: :review,
        name: "Review",
        required: false,
        status: :skipped,
        timing: "—",
        details: "Advisory review was skipped."
      }
    ]

    checks =
      case variant do
        "empty" ->
          []

        "running" ->
          Enum.map(checks, fn c ->
            if c.id == "test", do: %{c | status: :running, timing: "1 min elapsed"}, else: c
          end)

        "failed" ->
          Enum.map(checks, fn c ->
            if c.id == "test",
              do: %{c | status: :failed, details: "A test reported a failure."},
              else: c
          end)

        "passed" ->
          Enum.map(checks, &%{&1 | status: :passed})

        _ ->
          checks
      end

    %{
      id: "verification-#{variant}",
      data: %{
        checks: checks,
        required_ids: if(variant == "empty", do: [], else: ["format", "test", "build"])
      }
    }
  end

  def fixture(_, _), do: %{}
end
