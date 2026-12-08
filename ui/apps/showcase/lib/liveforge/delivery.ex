defmodule Liveforge.Delivery do
  @moduledoc "Bounded, presentation-only delivery data and pure demo transitions."
  @limit 50
  @statuses ~w(queued running blocked complete failed)
  @outcomes ~w(queued running blocked complete failed cancelled)

  def attributes("task_queue", variant) do
    tasks = [
      %{
        id: "task-31",
        title: "Refresh authentication token",
        status: "running",
        owner: "Wraith-01",
        session_id: "sf-142"
      },
      %{
        id: "task-30",
        title: "Add regression coverage",
        status: "queued",
        owner: "Wraith-02",
        session_id: "sf-143"
      },
      %{
        id: "task-29",
        title: "Repair worktree",
        status: "failed",
        owner: "Wraith-03",
        session_id: "sf-144"
      },
      %{
        id: "task-28",
        title: "Update documentation",
        status: "complete",
        owner: "Wraith-04",
        session_id: "sf-145"
      }
    ]

    %{
      tasks: if(variant == "empty", do: [], else: tasks),
      query: if(variant == "filtered", do: "regression", else: ""),
      status: "all",
      selected_id:
        if(variant == "empty",
          do: nil,
          else: if(variant == "filtered", do: "task-30", else: "task-31")
        )
    }
  end

  def attributes("run_history", variant) do
    attempts = [
      %{
        id: "run-142-2",
        attempt: 2,
        title: "Attempt 2",
        outcome: "running",
        duration_seconds: 91,
        commit: "a7c32de",
        summary: "Verification is in progress.",
        session_id: "sf-142"
      },
      %{
        id: "run-142-1",
        attempt: 1,
        title: "Attempt 1",
        outcome: "failed",
        duration_seconds: 382,
        commit: "b2d46ac",
        summary: "One integration check failed; review the session for details.",
        session_id: "sf-142"
      },
      %{
        id: "run-143-1",
        attempt: 1,
        title: "Attempt 1",
        outcome: "queued",
        duration_seconds: nil,
        commit: "Unknown",
        summary: "Waiting for a worker.",
        session_id: "sf-143"
      },
      %{
        id: "run-144-1",
        attempt: 1,
        title: "Attempt 1",
        outcome: "failed",
        duration_seconds: 264,
        commit: "c8e12bf",
        summary: "Worktree preparation failed.",
        session_id: "sf-144"
      },
      %{
        id: "run-145-1",
        attempt: 1,
        title: "Attempt 1",
        outcome: "complete",
        duration_seconds: 211,
        commit: "d9f23ac",
        summary: "Documentation update completed.",
        session_id: "sf-145"
      }
    ]

    %{
      attempts: if(variant == "empty", do: [], else: attempts),
      selected_id: if(variant == "failed", do: "run-142-1", else: "run-142-2")
    }
  end

  def attributes(_, _), do: %{}

  def tasks(value), do: normalize(value, &task/1)
  def attempts(value), do: normalize(value, &attempt/1)

  defp normalize(value, fun) when is_list(value) do
    value
    |> Enum.take(@limit)
    |> Enum.filter(&(is_map(&1) and valid_id?(get(&1, :id))))
    |> Enum.uniq_by(&get(&1, :id))
    |> Enum.map(fun)
  end

  defp normalize(_, _), do: []

  defp task(m),
    do: %{
      id: :binary.copy(get(m, :id)),
      title: text(get(m, :title), "Untitled task", 120),
      owner: text(get(m, :owner), "Unassigned", 80),
      status: choice(get(m, :status), @statuses, "unknown"),
      session_id: session_id(get(m, :session_id))
    }

  defp attempt(m),
    do: %{
      id: :binary.copy(get(m, :id)),
      attempt: attempt_number(get(m, :attempt)),
      title: text(get(m, :title), "Untitled attempt", 120),
      outcome: choice(get(m, :outcome), @outcomes, "unknown"),
      duration_seconds: duration(get(m, :duration_seconds)),
      commit: text(get(m, :commit), "Unknown", 80),
      summary: text(get(m, :summary), "No summary reported.", 500),
      session_id: session_id(get(m, :session_id))
    }

  defp get(m, key), do: Map.get(m, key, Map.get(m, Atom.to_string(key)))
  defp choice(value, choices, fallback), do: Enum.find(choices, fallback, &(&1 == value))
  defp attempt_number(n) when is_integer(n) and n > 0 and n <= 1_000_000, do: n
  defp attempt_number(_), do: nil
  defp duration(n) when is_integer(n) and n >= 0 and n <= 31_536_000, do: n
  defp duration(_), do: nil

  # Reject overly large byte sequences before grapheme traversal, including combining-mark attacks.
  defp text(value, fallback, max) when is_binary(value) and byte_size(value) <= 2000 do
    if String.valid?(value), do: :binary.copy(String.slice(value, 0, max)), else: fallback
  end

  defp text(_, fallback, _), do: fallback
  def query(value), do: text(value, "", 100)
  def status(value), do: choice(value, ["all" | @statuses], "all")

  defp valid_id?(value)
       when is_binary(value) and byte_size(value) > 0 and byte_size(value) <= 80 do
    String.valid?(value) and Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/, value)
  end

  defp valid_id?(_), do: false
  defp session_id(value), do: if(valid_id?(value), do: :binary.copy(value), else: nil)

  def visible(tasks, query, status) do
    q = query(query) |> String.downcase()
    status = status(status)

    Enum.filter(tasks, fn task ->
      (status == "all" or task.status == status) and
        (q == "" or
           String.contains?(String.downcase(task.title <> " " <> task.owner <> " " <> task.id), q))
    end)
  end

  def selected_id(entries, id) do
    case Enum.find(entries, &(&1.id == id)) do
      %{id: stored_id} when is_binary(stored_id) -> :binary.copy(stored_id)
      _ -> nil
    end
  end

  def format_duration(nil), do: "Unknown"
  def format_duration(n), do: "#{div(n, 60)}m #{rem(n, 60)}s"

  @doc "Demo-only state transition; validates filters and selection against current caller data."
  def queue_event(state, %{"action" => "filter"} = params) when is_map(state) do
    %{
      query: query(Map.get(params, "query", "")),
      status: status(Map.get(params, "status", "all")),
      selected_id: selected_id(tasks(Map.get(state, :tasks)), Map.get(state, :selected_id))
    }
  end

  def queue_event(state, %{"action" => "select", "id" => id}) when is_map(state) do
    %{
      query: query(Map.get(state, :query)),
      status: status(Map.get(state, :status)),
      selected_id:
        selected_id(tasks(Map.get(state, :tasks)), id) ||
          selected_id(tasks(Map.get(state, :tasks)), Map.get(state, :selected_id))
    }
  end

  def queue_event(state, _) when is_map(state),
    do: %{
      query: query(Map.get(state, :query)),
      status: status(Map.get(state, :status)),
      selected_id: selected_id(tasks(Map.get(state, :tasks)), Map.get(state, :selected_id))
    }

  def history_event(attempts, params, current \\ nil)

  def history_event(attempts, %{"action" => "select", "id" => id}, current),
    do: selected_id(attempts(attempts), id) || selected_id(attempts(attempts), current)

  def history_event(attempts, _, current), do: selected_id(attempts(attempts), current)
end
