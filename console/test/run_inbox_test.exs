defmodule FactoryConsole.RunInboxTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Fixtures, RunInbox}

  @now ~U[2026-01-01 12:00:00Z]
  @max_age 300

  test "puts decisions, blockers, and failures first and omits running by default" do
    fixtures = Fixtures.snapshots(@now)

    assert Enum.map(RunInbox.rows(fixtures, @now, @max_age), & &1.status) == [
             :awaiting_decision,
             :blocked,
             :failed,
             :review_ready,
             :uncertain,
             :stale,
             :unavailable
           ]

    all = RunInbox.rows(fixtures, @now, @max_age, :all)
    assert List.last(all).status == :running
    assert length(all) == length(fixtures)
  end

  test "review-ready excludes stale, missing, and failed evidence" do
    ready = Enum.find(Fixtures.snapshots(@now), &(&1.stage == :review_ready))

    observations = [
      %{ready | id: "stale", observed_at: DateTime.add(@now, -@max_age - 1)},
      %{ready | id: "missing", pr: nil},
      %{ready | id: "failed", ci: :failed},
      %{ready | id: "unavailable", observed_at: nil},
      ready
    ]

    assert [%{id: id, status: :review_ready}] =
             RunInbox.rows(observations, @now, @max_age, :review_ready)

    assert id == ready.id

    assert %{status: :stale, evidence: %{ci: :passed}} =
             Enum.find(RunInbox.rows(observations, @now, @max_age), &(&1.id == "stale"))
  end

  test "orders the oldest observation first and breaks ties by run ID" do
    blocked = Enum.find(Fixtures.snapshots(@now), &(&1.stage == :blocked))

    observations = [
      %{blocked | id: "z"},
      %{blocked | id: "a"},
      %{blocked | id: "old", observed_at: DateTime.add(@now, -10)}
    ]

    for input <- [observations, Enum.reverse(observations)] do
      assert Enum.map(RunInbox.rows(input, @now, @max_age), & &1.id) == ["old", "a", "z"]
    end
  end

  test "returns an empty list without inventing a placeholder observation" do
    assert RunInbox.rows([], @now, @max_age) == []
  end
end
