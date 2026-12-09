defmodule FactoryConsole.RunInbox do
  @moduledoc """
  Read-only filtering and ordering for the operator's run list.

  All rows are classified at the same reference time. Within a status, the oldest
  observation goes first, then run ID breaks timestamp ties. Missing times go last.
  """

  alias FactoryConsole.RunDetail

  @priority [
    :awaiting_decision,
    :blocked,
    :failed,
    :review_ready,
    :uncertain,
    :stale,
    :unavailable,
    :running
  ]
  @ranks @priority |> Enum.with_index() |> Map.new()
  @attention @priority -- [:running]

  @doc "Project and sort a supplied list of observations without fetching or changing them."
  def rows(runs, now, max_age_seconds, filter \\ :needs_attention)
      when filter in [:needs_attention, :review_ready, :all] do
    runs
    |> Enum.map(&RunDetail.project(&1, now, max_age_seconds))
    |> Enum.filter(&matches?(filter, &1.status))
    |> Enum.sort_by(&sort_key/1)
  end

  defp matches?(:all, _), do: true
  defp matches?(:needs_attention, status), do: status in @attention
  defp matches?(:review_ready, status), do: status == :review_ready

  defp sort_key(row) do
    {
      Map.get(@ranks, row.status, length(@priority)),
      timestamp_key(row.observed_at),
      row.id
    }
  end

  defp timestamp_key(nil), do: {1, 0}
  defp timestamp_key(observed_at), do: {0, DateTime.to_unix(observed_at, :microsecond)}
end
