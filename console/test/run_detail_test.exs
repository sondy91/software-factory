defmodule FactoryConsole.RunDetailTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Fixtures, RunDetail}

  @now ~U[2026-01-01 12:00:00Z]
  @max_age 300

  test "exposes the selected run identity, source, and observed evidence" do
    run = fixture(:review_ready)

    assert RunDetail.project(run, @now, @max_age) == %{
             id: run.id,
             issue: run.issue,
             attempt: run.attempt,
             source: :synthetic,
             status: :review_ready,
             stage: :review_ready,
             freshness: :current,
             observed_at: @now,
             evidence: %{tests: :passed, ci: :passed, pull_request: 42},
             summary: nil,
             proposal: nil,
             commit: nil,
             issue_url: nil,
             pr_url: "https://example.invalid/pull/42",
             blocker: nil
           }
  end

  test "older passing evidence stays visible without marking the run ready" do
    run = fixture(:review_ready)
    detail = RunDetail.project(run, DateTime.add(@now, @max_age + 1), @max_age)

    assert detail.status == :stale
    assert detail.observed_at == @now
    assert detail.evidence == %{tests: :passed, ci: :passed, pull_request: 42}
  end

  test "distinguishes failed, incomplete, and unavailable evidence from readiness" do
    run = fixture(:review_ready)

    for {changed, expected} <- [
          {%{run | ci: :failed}, :failed},
          {%{run | tests: :missing}, :uncertain},
          {%{run | pr: nil}, :uncertain},
          {%{run | observed_at: nil}, :unavailable}
        ] do
      detail = RunDetail.project(changed, @now, @max_age)
      assert detail.status == expected
      assert detail.evidence.ci == changed.ci
      assert detail.evidence.tests == changed.tests
      assert detail.evidence.pull_request == changed.pr
    end
  end

  test "shows the reported problem and remedy only for a current blocker" do
    run = fixture(:blocked)

    assert RunDetail.project(run, @now, @max_age).blocker == %{
             problem: run.problem,
             remedy: run.remedy
           }

    stale = RunDetail.project(run, DateTime.add(@now, @max_age + 1), @max_age)
    assert stale.status == :stale
    assert stale.blocker == nil
  end

  defp fixture(stage), do: Enum.find(Fixtures.snapshots(@now), &(&1.stage == stage))
end
