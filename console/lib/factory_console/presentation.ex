defmodule FactoryConsole.Presentation do
  @moduledoc """
  Human labels, ages, freshness, and reason lines for read-only views.

  Labels are presentation only: classification stays in `FactoryConsole.Run`
  and data stays in the observation. Nothing here fetches or writes.
  """

  @status_labels %{
    running: "Running",
    blocked: "Blocked",
    awaiting_decision: "Needs decision",
    review_ready: "Ready for PR review",
    failed: "Failed",
    uncertain: "Needs reconciliation",
    stale: "Stale",
    unavailable: "Unavailable"
  }

  @stage_labels %{
    running: "running",
    blocked: "blocked",
    awaiting_decision: "awaiting decision",
    review_ready: "review ready",
    failed: "failed",
    uncertain: "uncertain",
    unavailable: "unavailable"
  }

  def status_label(status), do: Map.get(@status_labels, status, Atom.to_string(status))

  def stage_label(stage), do: Map.get(@stage_labels, stage, Atom.to_string(stage))

  def freshness(status) when status in [:stale, :unavailable], do: status
  def freshness(_status), do: :current

  def freshness_label(:current), do: "Current"
  def freshness_label(:stale), do: "Stale"
  def freshness_label(:unavailable), do: "Unavailable"

  def age_text(nil, _now), do: "No timestamp available"

  def age_text(%DateTime{} = observed_at, %DateTime{} = now) do
    seconds = max(DateTime.diff(now, observed_at, :second), 0)

    cond do
      seconds < 60 -> "just now"
      seconds < 3600 -> "#{div(seconds, 60)} minute#{plural(div(seconds, 60))} ago"
      seconds < 86_400 -> "#{div(seconds, 3600)} hour#{plural(div(seconds, 3600))} ago"
      true -> "#{div(seconds, 86_400)} day#{plural(div(seconds, 86_400))} ago"
    end
  end

  def observed_text(nil, _now), do: "No timestamp available"

  def observed_text(%DateTime{} = observed_at, %DateTime{} = now),
    do: "last observed #{age_text(observed_at, now)}"

  def reason(%{status: :blocked, blocker: %{problem: problem}}) when is_binary(problem),
    do: "Missing prerequisite: #{inspect(problem)}"

  def reason(%{status: :awaiting_decision}),
    do: "Pending operator decision; read-only in this phase"

  def reason(%{status: :failed, evidence: %{tests: :failed}}), do: "Test failed"
  def reason(%{status: :failed, evidence: %{ci: :failed}}), do: "CI failed"
  def reason(%{status: :failed}), do: "Run failed"

  def reason(%{status: :review_ready, evidence: %{pull_request: pr}}) when is_integer(pr),
    do: "Tests passed, CI passed, draft PR ##{pr}"

  def reason(%{status: :uncertain}), do: "Outcome uncertain"
  def reason(%{status: :stale}), do: "Last observation is older than the freshness window"
  def reason(%{status: :unavailable}), do: "No usable observation"
  def reason(%{status: :running}), do: "Running"
  def reason(_row), do: "No reason recorded"

  def evidence_label(:passed), do: "passed"
  def evidence_label(:failed), do: "failed"
  def evidence_label(:missing), do: "missing"
  def evidence_label(other), do: Atom.to_string(other)

  defp plural(1), do: ""
  defp plural(_), do: "s"
end
