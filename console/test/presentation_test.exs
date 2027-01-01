defmodule FactoryConsole.PresentationTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Fixtures, Presentation, RunDetail, RunInbox}

  @now ~U[2026-01-01 12:00:00Z]

  test "human labels cover every state and freshness is separate from stage" do
    assert Presentation.status_label(:awaiting_decision) == "Needs decision"
    assert Presentation.status_label(:uncertain) == "Needs reconciliation"
    assert Presentation.status_label(:review_ready) == "Ready for PR review"
    assert Presentation.stage_label(:running) == "running"
    assert Presentation.freshness_label(:stale) == "Stale"
    assert Presentation.freshness_label(:unavailable) == "Unavailable"

    stale = Fixtures.snapshots(@now) |> Enum.find(&(&1.id == "fixture-7"))
    detail = RunDetail.project(stale, @now, 3600)
    assert detail.status == :stale
    assert detail.stage == :running
    assert detail.freshness == :stale
    assert Presentation.observed_text(detail.observed_at, @now) =~ "hour"
  end

  test "ages and reasons for fixtures" do
    assert Presentation.age_text(nil, @now) == "No timestamp available"
    assert Presentation.age_text(@now, @now) == "just now"
    assert Presentation.age_text(DateTime.add(@now, -120), @now) == "2 minutes ago"

    rows = RunInbox.rows(Fixtures.snapshots(@now), @now, 3600)
    by_id = Map.new(rows, &{&1.id, &1})

    assert by_id["fixture-2"] |> Presentation.reason() =~ "synthetic prerequisite"
    assert Presentation.reason(by_id["fixture-3"]) =~ "Pending operator decision"
    assert Presentation.reason(by_id["fixture-5"]) == "Test failed"
    assert Presentation.reason(by_id["fixture-6"]) == "Outcome uncertain"
    assert Presentation.reason(by_id["fixture-4"]) == "Tests passed, CI passed, draft PR #42"
    assert Presentation.reason(by_id["fixture-8"]) == "No usable observation"
  end

  test "stylesheet keeps focus visible, narrow single column, and dark-on-light badges" do
    css = File.read!(Path.join([__DIR__, "..", "priv", "static", "css", "console.css"]))
    assert css =~ ":focus-visible"
    assert css =~ "outline: 3px solid"
    assert css =~ "@media (max-width: 899px)"
    assert css =~ ".layout.has-detail .list-pane"
    assert css =~ "display: none"
    assert css =~ "--ink: #1a1a1a"
    assert css =~ "--disabled-ink: #595959"

    js = File.read!(Path.join([__DIR__, "..", "priv", "static", "js", "console.js"]))
    assert js =~ "ArrowDown"
    assert js =~ "ArrowUp"
    assert js =~ "data-run-row"
  end
end
