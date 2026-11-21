defmodule FactoryConsole.FixturesTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Fixtures, Run}

  @now ~U[2026-01-01 12:00:00Z]
  @max_age 300

  test "synthetic snapshots cover every operator state" do
    fixtures = Fixtures.snapshots(@now)

    assert Enum.map(fixtures, &Run.classify(&1, @now, @max_age)) == [
             :running,
             :blocked,
             :awaiting_decision,
             :review_ready,
             :failed,
             :uncertain,
             :stale,
             :unavailable
           ]

    assert Enum.all?(fixtures, &(&1.source == :synthetic))
    assert Enum.uniq_by(fixtures, & &1.id) == fixtures
    blocked = Enum.find(fixtures, &(&1.stage == :blocked))
    assert byte_size(blocked.problem) > 0
    assert byte_size(blocked.remedy) > 0
  end

  test "review readiness requires positive evidence from tests, CI and a PR" do
    ready = Enum.find(Fixtures.snapshots(@now), &(&1.stage == :review_ready))

    for missing <- [%{ready | tests: :missing}, %{ready | ci: :missing}, %{ready | pr: nil}] do
      assert Run.classify(missing, @now, @max_age) == :uncertain
    end

    assert Run.classify(%{ready | ci: :failed}, @now, @max_age) == :failed
    assert Run.classify(%{ready | observed_at: nil}, @now, @max_age) == :unavailable
    assert Run.classify(ready, DateTime.add(@now, @max_age), @max_age) == :review_ready
    assert Run.classify(ready, DateTime.add(@now, @max_age + 1), @max_age) == :stale
  end
end
