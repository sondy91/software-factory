defmodule FactoryConsole.Run do
  @moduledoc """
  A synthetic run observation. Its stage describes the last known run state.
  Classification also considers whether the observation and review evidence are usable.
  """

  @enforce_keys [:id, :issue, :attempt, :observed_at, :stage]
  defstruct @enforce_keys ++
              [
                source: :synthetic,
                problem: nil,
                remedy: nil,
                tests: :missing,
                ci: :missing,
                pr: nil,
                summary: nil,
                proposal: nil,
                commit: nil,
                issue_url: nil,
                pr_url: nil
              ]

  @doc """
  Classifies a snapshot using the caller's freshness window in seconds.
  An observation exactly at the freshness limit is still current.
  """
  def classify(%__MODULE__{observed_at: nil}, %DateTime{}, _max_age_seconds), do: :unavailable

  def classify(%__MODULE__{} = run, %DateTime{} = now, max_age_seconds)
      when is_integer(max_age_seconds) and max_age_seconds >= 0 do
    if DateTime.compare(run.observed_at, DateTime.add(now, -max_age_seconds)) == :lt do
      :stale
    else
      classify_current(run)
    end
  end

  defp classify_current(%__MODULE__{tests: :failed}), do: :failed
  defp classify_current(%__MODULE__{ci: :failed}), do: :failed

  defp classify_current(%__MODULE__{stage: :review_ready, tests: :passed, ci: :passed, pr: pr})
       when is_integer(pr) and pr > 0,
       do: :review_ready

  defp classify_current(%__MODULE__{stage: :review_ready}), do: :uncertain
  defp classify_current(%__MODULE__{stage: stage}), do: stage
end
