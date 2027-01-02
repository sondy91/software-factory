Code.require_file("factory_run_state.exs", __DIR__)
Code.require_file("factory_quest.exs", __DIR__)
ExUnit.start()

defmodule FactoryQuestTest do
  use ExUnit.Case

  @fixture Path.join([__DIR__, "..", "docs", "fixtures", "factory-outcome-evidence.json"])

  setup do
    dir =
      Path.join(System.tmp_dir!(), "quest-#{Base.encode16(:crypto.strong_rand_bytes(6))}")

    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir, fixture: fixture(), outcome: fixture()["outcome"]}
  end

  defp fixture, do: @fixture |> File.read!() |> JSON.decode!()

  defp obs(fixture, name), do: fixture["observations"][name]

  defp verified_inputs(fixture),
    do: ["criteria", "checks", "review", "merge"] |> Enum.map(&obs(fixture, &1))

  test "fixture scenarios match their expected projections", %{fixture: fixture, outcome: outcome} do
    for scenario <- fixture["scenarios"] do
      inputs = Enum.map(scenario["inputs"], &obs(fixture, &1))
      assert {:ok, quest} = FactoryQuest.replay(outcome, inputs)
      expected = scenario["expected"]
      assert quest["status"] == expected["state"], scenario["name"]

      assert quest["verified_outcome_count"] == expected["verified_outcome_count"],
             scenario["name"]

      assert quest["accepted"] == expected["accepted"], scenario["name"]
      assert quest["duplicates"] == expected["duplicates"], scenario["name"]
      assert quest["rejected"] == expected["rejected"], scenario["name"]

      if expected["missing"],
        do: assert(quest["missing"] == expected["missing"], scenario["name"])
    end
  end

  test "a green check for another candidate is stale and leaves the check missing", %{
    fixture: fixture,
    outcome: outcome
  } do
    stale = %{obs(fixture, "checks") | "candidate_sha" => String.duplicate("c", 40)}
    {:ok, quest} = FactoryQuest.new(outcome)
    assert {:ok, quest, :rejected} = FactoryQuest.apply_observation(quest, stale)
    assert quest["status"] == "unverified"
    assert "check:Quality:Repository quality" in quest["missing"]
    assert quest["observations"] == []
  end

  test "a green check without accepted criteria does not verify", %{
    fixture: fixture,
    outcome: outcome
  } do
    {:ok, quest} =
      FactoryQuest.replay(outcome, [
        obs(fixture, "checks"),
        obs(fixture, "review"),
        obs(fixture, "merge")
      ])

    assert quest["status"] == "unverified"
    assert quest["missing"] == ["criterion:release_status_documented"]
  end

  test "observations verify in any delivery order", %{fixture: fixture, outcome: outcome} do
    {:ok, quest} = FactoryQuest.replay(outcome, Enum.reverse(verified_inputs(fixture)))
    assert quest["status"] == "verified" and quest["verified_outcome_count"] == 1
  end

  defp correction(fixture, decision, occurred_at) do
    %{
      "schema_version" => 1,
      "outcome_id" => fixture["outcome"]["id"],
      "run_id" => "run:00000000-0000-4000-8000-000000000001",
      "attempt_id" => "attempt:00000000-0000-4000-8000-000000000002",
      "candidate_sha" => fixture["outcome"]["candidate_sha"],
      "policy_version" => "factory-outcome@1",
      "event_id" => "correction-#{decision}",
      "kind" => "outcome.#{decision}",
      "source" => "factory_host",
      "occurrence_key" => "correction:#{decision}:1",
      "occurred_at" => occurred_at,
      "recorded_at" => occurred_at,
      "verifier" => %{"kind" => "human_operator", "id" => "operator:fixture-reviewer"},
      "evidence" => [
        %{
          "kind" => "outcome_correction",
          "id" => "correction-#{decision}",
          "criteria_revision" => fixture["outcome"]["criteria_revision"],
          "decision" => decision
        }
      ]
    }
  end

  test "reopening a verified quest requires every requirement again", %{
    fixture: fixture,
    outcome: outcome
  } do
    {:ok, quest} = FactoryQuest.replay(outcome, verified_inputs(fixture))
    assert quest["status"] == "verified"

    {:ok, quest, :accepted} =
      FactoryQuest.apply_observation(
        quest,
        correction(fixture, "reopened", "2026-01-01T13:00:00Z")
      )

    assert quest["status"] == "unverified"
    assert quest["verified_outcome_count"] == 0

    assert quest["missing"] == [
             "criterion:release_status_documented",
             "check:Quality:Repository quality",
             "review.accepted",
             "merge.observed"
           ]
  end

  test "reverting a quest withdraws it and worker corrections are rejected", %{
    fixture: fixture,
    outcome: outcome
  } do
    {:ok, quest} = FactoryQuest.replay(outcome, verified_inputs(fixture))

    {:ok, quest, :accepted} =
      FactoryQuest.apply_observation(
        quest,
        correction(fixture, "reverted", "2026-01-01T13:00:00Z")
      )

    assert quest["status"] == "withdrawn" and quest["missing"] == []

    worker_correction =
      correction(fixture, "reopened", "2026-01-01T14:00:00Z")
      |> Map.put("source", "worker")

    {:ok, _quest, :rejected} = FactoryQuest.apply_observation(quest, worker_correction)
  end

  test "duplicate deliveries have one effect and a conflicting redelivery is held", %{
    fixture: fixture,
    outcome: outcome
  } do
    {:ok, quest} = FactoryQuest.replay(outcome, verified_inputs(fixture))

    assert {:ok, quest, :duplicate} =
             FactoryQuest.apply_observation(quest, obs(fixture, "checks_redelivered"))

    assert quest["status"] == "verified" and length(quest["observations"]) == 4

    conflicting = %{
      obs(fixture, "checks")
      | "evidence" => [%{first_evidence(obs(fixture, "checks")) | "conclusion" => "failure"}]
    }

    assert {:ok, quest, :conflict} = FactoryQuest.apply_observation(quest, conflicting)
    assert quest["status"] == "unverified" and quest["conflicts"] != []
  end

  test "a later-arriving older check does not supersede a newer failure", %{
    fixture: fixture,
    outcome: outcome
  } do
    failure = %{
      obs(fixture, "checks")
      | "occurred_at" => "2026-01-01T12:05:00Z",
        "occurrence_key" => "repo:123456:check:300:revision:2",
        "evidence" => [%{first_evidence(obs(fixture, "checks")) | "conclusion" => "failure"}]
    }

    {:ok, quest} = FactoryQuest.replay(outcome, [failure])
    assert {:ok, quest, :rejected} = FactoryQuest.apply_observation(quest, obs(fixture, "checks"))
    assert "check:Quality:Repository quality" in quest["missing"]
  end

  test "persistence through run-state survives reload and replays identically", %{
    dir: dir,
    fixture: fixture,
    outcome: outcome
  } do
    record = %{
      "issue_id" => "00000000-0000-4000-8000-000000000104",
      "issue_key" => "AS-104",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => String.duplicate("a", 40)
    }

    FactoryRunState.create!(dir, record, claim_id: "claim-1")
    FactoryQuest.attach!(dir, outcome)
    assert {:ok, _state, :accepted} = FactoryQuest.record!(dir, obs(fixture, "criteria"))
    {:ok, _state, :accepted} = FactoryQuest.record!(dir, obs(fixture, "checks"))

    {:ok, _state, :accepted} =
      FactoryQuest.record!(dir, obs(fixture, "review"), claim_id: "claim-1")

    {:ok, _state, :accepted} = FactoryQuest.record!(dir, obs(fixture, "merge"))
    assert {:ok, stored} = FactoryQuest.quest(dir)
    assert stored["status"] == "verified"

    # Restart: reload from disk, then a redelivery is still one duplicate.
    assert {:ok, _state, :duplicate} =
             FactoryQuest.record!(dir, obs(fixture, "checks_redelivered"))

    assert {:ok, replayed} = FactoryQuest.replay(outcome, verified_inputs(fixture))

    assert FactoryQuest.quest(dir)
           |> elem(1)
           |> Map.take(["status", "missing", "observations", "verified_outcome_count"]) ==
             Map.take(replayed, ["status", "missing", "observations", "verified_outcome_count"])

    # Claim fencing still applies to quest writes.
    assert {:error, :stale_claim} =
             FactoryQuest.record!(dir, obs(fixture, "criteria"), claim_id: "wrong")
  end

  defp first_evidence(observation), do: List.first(observation["evidence"])
end
