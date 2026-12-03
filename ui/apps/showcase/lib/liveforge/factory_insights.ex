defmodule Liveforge.FactoryInsights do
  @moduledoc "Bounded, presentation-only adapters and fictional fixtures for factory insights."
  @statuses ~w(running queued complete failed awaiting approved denied pending cancelled)
  @max_count 1_000_000_000_000

  def attributes("subagent_activity", variant) do
    parent = %{
      name: "Coordinator",
      role: "Parent session",
      status: "running",
      activity: "Coordinating implementation",
      progress: 58,
      session_id: nil
    }

    children = [
      %{
        name: "Wraith-01",
        role: "Implementation",
        status: "running",
        activity: "Updating token refresh",
        progress: 65,
        session_id: "sf-142"
      },
      %{
        name: "Wraith-02",
        role: "Verification",
        status: "awaiting",
        activity: "Waiting for operator approval",
        progress: nil,
        session_id: "sf-143"
      },
      %{
        name: "Wraith-04",
        role: "Review",
        status: "complete",
        activity: "Draft ready for review",
        progress: 100,
        session_id: "sf-145"
      }
    ]

    %{
      parent: if(variant == "empty", do: nil, else: parent),
      agents:
        if(variant == "empty",
          do: [],
          else:
            if(variant == "failed",
              do: [
                %{
                  hd(children)
                  | name: "Wraith-03",
                    status: "failed",
                    activity: "Verification failed; inspect stderr",
                    session_id: "sf-144"
                }
              ],
              else: children
            )
        )
    }
  end

  def attributes("context_metrics", variant) do
    metrics = %{
      used: 84_000,
      capacity: 128_000,
      input: 62_000,
      output: 22_000,
      cached: 18_000,
      cost: 0.42,
      budget: 1.00,
      currency: "USD"
    }

    %{
      metrics:
        case variant do
          "empty" -> nil
          "unknown" -> %{used: 42_000, input: 42_000}
          "overlimit" -> %{metrics | used: 140_000, cost: 1.20}
          _ -> metrics
        end
    }
  end

  def attributes(_, _), do: %{}

  def agents(list) when is_list(list), do: list |> Enum.take(50) |> Enum.map(&agent/1)
  def agents(_), do: []

  def agent(value) when is_map(value) do
    status = get(value, :status)

    %{
      name: text(get(value, :name), "Unnamed agent"),
      role: text(get(value, :role), "Agent"),
      activity: text(get(value, :activity), "No activity reported"),
      status: if(status in @statuses, do: status, else: "unknown"),
      progress: percent(get(value, :progress)),
      session_id: session_id(get(value, :session_id))
    }
  end

  def agent(_), do: agent(%{})

  def metrics(value) when is_map(value) do
    %{
      used: count(get(value, :used)),
      capacity: positive_count(get(value, :capacity)),
      input: count(get(value, :input)),
      output: count(get(value, :output)),
      cached: count(get(value, :cached)),
      cost: money(get(value, :cost)),
      budget: money(get(value, :budget)),
      currency: currency(get(value, :currency))
    }
  end

  def metrics(_), do: nil
  defp get(map, key), do: Map.get(map, key, Map.get(map, Atom.to_string(key)))

  defp text(value, fallback) when is_binary(value) and byte_size(value) <= 1000 do
    if String.valid?(value), do: String.slice(value, 0, 160), else: fallback
  end

  defp text(_, fallback), do: fallback
  defp percent(value) when is_integer(value) and value >= 0 and value <= 100, do: value
  defp percent(_), do: nil
  defp count(value) when is_integer(value) and value >= 0 and value <= @max_count, do: value
  defp count(_), do: nil

  defp positive_count(value) when is_integer(value) and value > 0 and value <= @max_count,
    do: value

  defp positive_count(_), do: nil
  defp money(value) when is_number(value) and value >= 0 and value <= @max_count, do: value
  defp money(_), do: nil
  defp currency(value) when value in ["USD", "EUR", "GBP"], do: value
  defp currency(_), do: nil

  defp session_id(value) when is_binary(value) and byte_size(value) <= 80 do
    if Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/, value), do: value, else: nil
  end

  defp session_id(_), do: nil
end
