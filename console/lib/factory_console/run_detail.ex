defmodule FactoryConsole.RunDetail do
  @moduledoc """
  Read-only data for inspecting one run observation in the console.

  The status is the classification at the caller's reference time. The evidence values are
  from the original observation, not a fresh check of an external service. A caller must not
  infer review readiness from those values alone.
  """

  alias FactoryConsole.Run

  @doc "Project a selected observation; does not fetch or mutate a run."
  def project(%Run{} = run, %DateTime{} = now, max_age_seconds) do
    status = Run.classify(run, now, max_age_seconds)

    %{
      id: run.id,
      issue: run.issue,
      attempt: run.attempt,
      source: run.source,
      status: status,
      stage: run.stage,
      freshness: freshness(status),
      observed_at: run.observed_at,
      evidence: %{tests: run.tests, ci: run.ci, pull_request: run.pr},
      summary: run.summary,
      proposal: run.proposal,
      commit: run.commit,
      issue_url: run.issue_url,
      pr_url: run.pr_url,
      blocker: blocker(status, run)
    }
  end

  defp freshness(status) when status in [:stale, :unavailable], do: status
  defp freshness(_status), do: :current

  defp blocker(:blocked, run), do: %{problem: run.problem, remedy: run.remedy}
  defp blocker(_status, _run), do: nil
end
