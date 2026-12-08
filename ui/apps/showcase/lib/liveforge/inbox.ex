defmodule Liveforge.Inbox do
  @moduledoc "Deterministic operator attention items for the factory preview."

  def entries do
    [
      %{
        id: "blocked-144",
        kind: "blocked",
        title: "Workspace cleanup verification failed",
        detail:
          "The cleanup regression left a workspace directory behind. Inspect the failed run before deciding what to do next.",
        session_id: "sf-144",
        run_id: "1867",
        task_id: "144",
        source: "SF-144",
        session_label: "Inspect session"
      },
      %{
        id: "clarification-143",
        kind: "clarification",
        title: "Retry policy needs a decision",
        detail:
          "The sample queue retry policy is waiting for operator input before the draft can proceed.",
        session_id: "sf-143",
        run_id: "1868",
        task_id: "143",
        source: "SF-143",
        session_label: "Open session"
      },
      %{
        id: "approval-142",
        kind: "approval",
        title: "Publishing requires approval",
        detail:
          "Draft PR creation is gated until verification completes. Review the request in the session.",
        session_id: "sf-142",
        run_id: "1869",
        task_id: "142",
        source: "SF-142",
        session_label: "Review in session"
      }
    ]
  end

  def filter(value) when value in ~w(blocked clarification approval), do: value
  def filter(_), do: "all"

  def visible(entries, "all"), do: entries
  def visible(entries, filter), do: Enum.filter(entries, &(&1.kind == filter))

  def path("all"), do: "/factory/inbox"
  def path(filter), do: "/factory/inbox?" <> URI.encode_query(%{"filter" => filter(filter)})
end
