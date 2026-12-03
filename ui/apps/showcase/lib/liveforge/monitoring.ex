defmodule Liveforge.Monitoring do
  @moduledoc "Local, bounded fictional monitoring fixtures and notification transitions."
  @limit 20
  def notifications do
    [
      %{
        id: "n-103",
        kind: :warning,
        title: "Queue wait is elevated",
        detail: "Build queue median reached 2.4 minutes.",
        time: "10:12",
        read: false,
        destination: "/gallery/monitoring_charts"
      },
      %{
        id: "n-102",
        kind: :success,
        title: "Release checks completed",
        detail: "Run #842 passed all checks.",
        time: "10:08",
        read: false,
        destination: "/"
      },
      %{
        id: "n-101",
        kind: :info,
        title: "Worker returned to service",
        detail: "A build worker is available again after maintenance.",
        time: "09:52",
        read: true,
        destination: "/"
      }
    ]
  end

  def metrics do
    %{
      status: :ok,
      workers_busy: 3,
      workers_total: 4,
      outcomes: %{passed: 14, failed: 2, cancelled: 1},
      points: [
        %{time: "09:00", wait: 1.1, duration: 6.4, throughput: 2},
        %{time: "09:15", wait: 1.5, duration: 6.8, throughput: 3},
        %{time: "09:30", wait: 2.0, duration: 7.1, throughput: 2},
        %{time: "09:45", wait: 2.4, duration: 7.6, throughput: 3},
        %{time: "10:00", wait: 1.8, duration: 7.0, throughput: 4},
        %{time: "10:15", wait: 1.4, duration: 6.5, throughput: 3}
      ]
    }
  end

  def fixture("notifications", variant) do
    entries =
      case variant do
        "empty" -> []
        "no_results" -> notifications()
        _ -> notifications()
      end

    %{
      id: "notifications-#{variant}",
      entries: entries,
      filter: if(variant == "no_results", do: "failed", else: "all")
    }
  end

  def fixture("monitoring_charts", variant) do
    data =
      case variant do
        "empty" ->
          %{status: :empty, workers_busy: nil, workers_total: nil, outcomes: nil, points: []}

        "failed" ->
          %{status: :failed, workers_busy: nil, workers_total: nil, outcomes: nil, points: []}

        "partial" ->
          %{metrics() | status: :partial, outcomes: nil, points: []}

        _ ->
          metrics()
      end

    %{id: "monitoring-#{variant}", data: data}
  end

  def fixture(_, _), do: %{}

  @doc "Normalize public input before rendering; malformed fields become unavailable."
  def normalize_entries(entries) when is_list(entries) do
    entries
    |> Enum.take(@limit)
    |> Enum.filter(fn e -> is_map(e) and valid_id?(Map.get(e, :id)) end)
    |> Enum.uniq_by(&Map.get(&1, :id))
    |> Enum.map(fn e ->
      %{
        id: Map.fetch!(e, :id),
        kind: kind(Map.get(e, :kind)),
        title: text(Map.get(e, :title), 120, "Notification"),
        detail: text(Map.get(e, :detail), 300, ""),
        time: text(Map.get(e, :time), 40, ""),
        read: Map.get(e, :read) == true,
        destination:
          if(Map.get(e, :destination) in ["/", "/gallery/monitoring_charts"],
            do: Map.get(e, :destination),
            else: nil
          )
      }
    end)
  end

  def normalize_entries(_), do: []

  defp valid_id?(id) when is_binary(id),
    do: byte_size(id) > 0 and byte_size(id) <= 80 and String.valid?(id)

  defp valid_id?(_), do: false

  def normalize_metrics(data) when is_map(data) do
    busy = count(Map.get(data, :workers_busy))
    total = count(Map.get(data, :workers_total))

    {busy, total} =
      if is_number(busy) and is_number(total) and total > 0 and busy <= total,
        do: {busy, total},
        else: {nil, nil}

    outcomes =
      case Map.get(data, :outcomes) do
        m when is_map(m) ->
          values = Enum.map([:passed, :failed, :cancelled], &count(Map.get(m, &1)))

          if Enum.all?(values, &is_integer/1),
            do: Map.new(Enum.zip([:passed, :failed, :cancelled], values)),
            else: nil

        _ ->
          nil
      end

    points =
      case Map.get(data, :points) do
        list when is_list(list) ->
          list
          |> Enum.take(60)
          |> Enum.flat_map(fn p ->
            if is_map(p) do
              time = text(Map.get(p, :time), 40, "")
              values = Enum.map([:wait, :duration, :throughput], &number(Map.get(p, &1)))

              if time != "" and Enum.all?(values, &is_number/1),
                do: [Map.new(Enum.zip([:time, :wait, :duration, :throughput], [time | values]))],
                else: []
            else
              []
            end
          end)

        _ ->
          []
      end

    requested = Map.get(data, :status)

    status =
      cond do
        requested in [:failed, :empty] -> requested
        is_nil(total) and is_nil(outcomes) and points == [] -> :empty
        is_nil(total) or is_nil(outcomes) or points == [] or requested == :partial -> :partial
        true -> :ok
      end

    %{
      status: status,
      workers_busy: busy,
      workers_total: total,
      outcomes: outcomes,
      points: points
    }
  end

  def normalize_metrics(_), do: normalize_metrics(%{})

  defp text(value, max, fallback) when is_binary(value) do
    if String.valid?(value) do
      value
      |> binary_part(0, min(byte_size(value), max * 4))
      |> valid_prefix()
      |> String.slice(0, max)
    else
      fallback
    end
  end

  defp text(_, _, fallback), do: fallback

  defp valid_prefix(value) do
    if String.valid?(value),
      do: value,
      else: valid_prefix(binary_part(value, 0, byte_size(value) - 1))
  end

  defp kind(value) when value in [:info, :success, :warning, :danger, :error], do: value
  defp kind(_), do: :info
  defp count(value) when is_integer(value) and value >= 0 and value <= 1_000_000, do: value
  defp count(_), do: nil
  defp number(value) when is_number(value) and value >= 0 and value <= 1_000_000, do: value
  defp number(_), do: nil

  def unread(entries), do: Enum.count(entries, &(not &1.read))
  def visible(entries, "unread"), do: Enum.filter(entries, &(not &1.read))
  def visible(entries, "failed"), do: Enum.filter(entries, &(&1.kind in [:danger, :error]))
  def visible(entries, _), do: entries
  def retain(entries), do: Enum.take(entries, @limit)

  @doc "Returns updated entries and an optional allowlisted local destination. Unknown input is a no-op."
  def transition(entries, %{"action" => "mark_all"}),
    do: {Enum.map(normalize_entries(entries), &Map.put(&1, :read, true)), nil}

  def transition(entries, %{"action" => action, "id" => id})
      when action in ["dismiss", "open", "read"] do
    entries = normalize_entries(entries)
    item = Enum.find(entries, &(&1.id == id))

    case {action, item} do
      {_, nil} ->
        {entries, nil}

      {"dismiss", _} ->
        {Enum.reject(entries, &(&1.id == id)), nil}

      {_, item} ->
        updated =
          Enum.map(entries, fn entry ->
            if entry.id == id, do: %{entry | read: true}, else: entry
          end)

        destination =
          if action == "open" and item.destination in ["/", "/gallery/monitoring_charts"],
            do: item.destination,
            else: nil

        {updated, destination}
    end
  end

  def transition(entries, _), do: {normalize_entries(entries), nil}
end
