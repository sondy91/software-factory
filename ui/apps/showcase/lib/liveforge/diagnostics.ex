defmodule Liveforge.Diagnostics do
  @moduledoc "Bounded, caller-supplied test results and stack frames. No files are read."
  @statuses [:passed, :failed, :skipped, :running, :unknown]
  @filters ~w(all failed passed skipped running unknown)
  @max 40
  @input_bytes 8192

  def test_results(data) when is_map(data) do
    {suites, invalid} = items(Map.get(data, :suites), &suite/1)
    statuses = Enum.flat_map(suites, fn s -> Enum.map(s.tests, & &1.status) end)
    invalid = invalid or Enum.any?(suites, & &1.invalid)

    %{
      suites: suites,
      status: aggregate(Enum.map(suites, & &1.status), invalid),
      invalid: invalid,
      counts: Map.new(@statuses, fn status -> {status, Enum.count(statuses, &(&1 == status))} end)
    }
  end

  def test_results(_), do: test_results(%{})

  def stack_trace(data) when is_map(data) do
    {frames, invalid} = items(Map.get(data, :frames), &frame/1)
    %{error: text(Map.get(data, :error), 500, "Unknown error"), frames: frames, invalid: invalid}
  end

  def stack_trace(_), do: stack_trace(%{})

  def test_filter(_data, current, params) do
    current = if current in @filters, do: :binary.copy(current), else: "all"
    value = if is_map(params), do: Map.get(params, "filter"), else: nil

    if is_binary(value) and byte_size(value) <= 16 and value in @filters,
      do: :binary.copy(value),
      else: current
  end

  def select_frame(data, current, params) do
    frames = stack_trace(data).frames
    ids = Enum.map(frames, & &1.id)
    current = if valid_id?(current) and current in ids, do: :binary.copy(current), else: nil
    value = if is_map(params), do: Map.get(params, "frame_id"), else: nil
    if valid_id?(value) and value in ids, do: :binary.copy(value), else: current
  end

  def filter_tests(suites, filter) when filter in @filters do
    Enum.flat_map(suites, fn suite ->
      tests =
        if filter == "all",
          do: suite.tests,
          else: Enum.filter(suite.tests, &(Atom.to_string(&1.status) == filter))

      if tests == [], do: [], else: [%{suite | tests: tests}]
    end)
  end

  def filter_tests(suites, _), do: suites

  defp suite(item) do
    {tests, invalid} = items(Map.get(item, :tests), &test/1)

    %{
      name: text(Map.get(item, :name), 160, "Suite"),
      tests: tests,
      invalid: invalid,
      status: aggregate(Enum.map(tests, & &1.status), invalid)
    }
  end

  defp test(item) do
    status = Map.get(item, :status)

    %{
      name: text(Map.get(item, :name), 160, "Test"),
      status: if(status in @statuses, do: status, else: :unknown),
      duration: text(Map.get(item, :duration), 80, ""),
      error: text(Map.get(item, :error), 2000, "")
    }
  end

  defp frame(item) do
    %{
      function: text(Map.get(item, :function), 160, "Unknown function"),
      file: text(Map.get(item, :file), 240, "Unknown file"),
      line: line(Map.get(item, :line)),
      snippet: text(Map.get(item, :snippet), 4000, ""),
      framework: Map.get(item, :framework) == true
    }
  end

  defp line(n) when is_integer(n) and n > 0 and n <= 10_000_000, do: n
  defp line(_), do: nil

  defp aggregate(statuses, invalid) do
    cond do
      :failed in statuses -> :failed
      :running in statuses -> :running
      invalid or statuses == [] or :unknown in statuses -> :unknown
      Enum.all?(statuses, &(&1 == :passed)) -> :passed
      Enum.all?(statuses, &(&1 == :skipped)) -> :skipped
      true -> :unknown
    end
  end

  defp items(list, mapper) do
    {candidates, overflow} = take(list, @max, [])

    {result, invalid, _} =
      Enum.reduce(candidates, {[], overflow, MapSet.new()}, fn item, {acc, bad, seen} ->
        id = if is_map(item), do: Map.get(item, :id), else: nil

        if valid_id?(id) and not MapSet.member?(seen, id) do
          id = :binary.copy(id)
          {[Map.put(mapper.(item), :id, id) | acc], bad, MapSet.put(seen, id)}
        else
          {acc, true, seen}
        end
      end)

    {Enum.reverse(result), invalid}
  end

  defp take([], _, acc), do: {Enum.reverse(acc), false}
  defp take([_ | _], 0, acc), do: {Enum.reverse(acc), true}
  defp take([h | t], n, acc), do: take(t, n - 1, [h | acc])
  defp take(_, _, acc), do: {Enum.reverse(acc), true}

  defp valid_id?(id) when is_binary(id),
    do: byte_size(id) > 0 and byte_size(id) <= 80 and String.valid?(id) and String.trim(id) != ""

  defp valid_id?(_), do: false

  defp text(value, limit, fallback) when is_binary(value) do
    if byte_size(value) <= @input_bytes and String.valid?(value) do
      value |> String.graphemes() |> Enum.take(limit) |> IO.iodata_to_binary() |> :binary.copy()
    else
      fallback
    end
  end

  defp text(_, _, fallback), do: fallback

  def fixture("test_results", variant) do
    status =
      case variant do
        "failed" -> :failed
        "running" -> :running
        _ -> :passed
      end

    suites =
      if variant == "empty",
        do: [],
        else: [
          %{
            id: "unit",
            name: "Unit tests",
            tests: [
              %{id: "parser", name: "parses a valid request", status: :passed, duration: "12 ms"},
              %{
                id: "retry",
                name: "retries a failed request",
                status: status,
                duration: "48 ms",
                error: if(status == :failed, do: "Expected 2 attempts, received 1", else: "")
              }
            ]
          },
          %{
            id: "integration",
            name: "Integration tests",
            tests: [%{id: "api", name: "returns a response", status: :skipped, duration: "—"}]
          }
        ]

    %{id: "test-results-#{variant}", data: %{suites: suites}, filter: "all"}
  end

  def fixture("stack_trace", variant) do
    frames =
      if variant == "empty",
        do: [],
        else: [
          %{
            id: "handler",
            function: "handle_request/1",
            file: "lib/app/handler.ex",
            line: 42,
            snippet: "result = parse(input)\n{:ok, result}",
            framework: false
          },
          %{
            id: "router",
            function: "dispatch/2",
            file: "lib/app/router.ex",
            line: 18,
            snippet: "Handler.handle_request(request)",
            framework: false
          },
          %{
            id: "server",
            function: "call/2",
            file: "lib/framework/server.ex",
            line: 103,
            framework: true
          }
        ]

    %{
      id: "stack-trace-#{variant}",
      data: %{
        error: if(variant == "unknown", do: nil, else: "ArgumentError: invalid request"),
        frames: frames
      },
      selected_frame: if(frames == [], do: nil, else: "handler")
    }
  end

  def fixture(_, _), do: %{}
end
