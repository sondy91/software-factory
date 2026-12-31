defmodule FactoryConsole.GuildTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Guild, GuildFixtures}

  test "verified fixture projects one completion with provenance and survives replay" do
    outcome = GuildFixtures.verified_outcome()
    observations = GuildFixtures.verified_observations()

    projection = Guild.project(outcome, observations)

    assert projection.state == :verified
    assert projection.verified_outcome_count == 1
    assert projection.accepted == 4
    assert projection.missing == []
    assert length(projection.provenance) == 4
    assert Guild.project(outcome, Enum.reverse(observations)) == projection
    assert Guild.project(outcome, observations ++ observations) == %{projection | duplicates: 4}
  end

  test "worker self-report cannot verify and missing human acceptance stays unverified" do
    outcome = GuildFixtures.verified_outcome()

    worker_claim = %{
      schema_version: 1,
      outcome_id: outcome.id,
      run_id: "run:1",
      attempt_id: "attempt:1",
      candidate_sha: outcome.candidate_sha,
      policy_version: outcome.policy_version,
      event_id: nil,
      kind: "review.accepted",
      source: "worker",
      occurrence_key: "worker-report:report-9:revision:1",
      occurred_at: ~U[2026-01-01 12:02:00Z],
      recorded_at: ~U[2026-01-01 12:02:01Z],
      verifier: %{kind: "worker", id: "worker:fixture"},
      evidence: [%{kind: "worker_report", id: "report-9"}]
    }

    inputs =
      Enum.reject(GuildFixtures.verified_observations(), &(&1.kind == "review.accepted")) ++
        [worker_claim]

    projection = Guild.project(outcome, inputs)

    assert projection.state == :unverified
    assert projection.rejected == 1
    assert "review.accepted" in projection.missing
  end

  test "real AS-104 facts show CI and merge but not a completion" do
    projection = Guild.project(GuildFixtures.real_outcome(), GuildFixtures.real_observations())

    assert projection.state == :unverified
    assert projection.verified_outcome_count == 0
    assert "criterion.accepted" in projection.missing
    assert "review.accepted" in projection.missing
  end

  test "trusted reopen and revert correct the projection while retaining history" do
    outcome = GuildFixtures.verified_outcome()
    base = GuildFixtures.verified_observations()

    correction = fn kind, at ->
      %{
        schema_version: 1,
        outcome_id: outcome.id,
        run_id: "run:1",
        attempt_id: "attempt:1",
        candidate_sha: outcome.candidate_sha,
        policy_version: outcome.policy_version,
        event_id: nil,
        kind: kind,
        source: "factory_host",
        occurrence_key: "#{kind}:#{DateTime.to_iso8601(at)}",
        occurred_at: at,
        recorded_at: at,
        verifier: %{kind: "human_operator", id: "operator:fixture-reviewer"},
        evidence: [%{kind: "correction", id: kind}]
      }
    end

    reopened =
      Guild.project(outcome, base ++ [correction.("outcome.reopened", ~U[2026-01-01 12:05:00Z])])

    assert reopened.state == :unverified
    assert length(reopened.provenance) == 5

    reverted =
      Guild.project(outcome, base ++ [correction.("outcome.reverted", ~U[2026-01-01 12:06:00Z])])

    assert reverted.state == :withdrawn
  end

  test "provider and session switch preserves worker identity and history" do
    worker = GuildFixtures.worker()

    assert worker.id == "worker:builder-1"
    assert Enum.map(worker.history, & &1.provider) == ["codex", "grok"]

    switched = Guild.record_session(worker, "codex", "session-codex-2", ~U[2026-01-01 12:05:00Z])
    assert switched.id == worker.id
    assert length(switched.history) == 3
  end
end
