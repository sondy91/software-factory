Code.require_file("factory_quest_adapter.exs", __DIR__)
Code.require_file("factory_quest_record.exs", __DIR__)
ExUnit.start()

defmodule FactoryQuestAdapterTest do
  use ExUnit.Case, async: true

  @issue_id "11111111-1111-1111-1111-111111111111"
  @candidate String.duplicate("a", 40)
  @merge_sha String.duplicate("b", 40)

  setup do
    base = Path.join(System.tmp_dir!(), "quest-adapter-#{System.unique_integer([:positive])}")
    root = Path.join([base, "queue", "runs", "AS-1-0123456789abcdef"])
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(base) end)

    FactoryRunState.create!(root, %{
      "issue_id" => @issue_id,
      "issue_key" => "AS-1",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => String.duplicate("c", 40)
    })

    spec = %{
      "issue_id" => @issue_id,
      "criteria_revision" => "crit-v1",
      "required_criteria" => ["first"],
      "policy_version" => "factory-outcome@1",
      "repository_id" => "123456",
      "pr_number" => 42,
      "base_ref" => "main",
      "candidate_sha" => @candidate,
      "required_checks" => [%{"workflow" => "Quality", "job" => "Repository quality"}]
    }

    spec_path = Path.join(base, "spec.json")
    File.write!(spec_path, JSON.encode!(spec))
    FactoryQuestRecord.attach!(root, spec_path)
    %{root: root}
  end

  defp merged_pr do
    %{
      "state" => "MERGED",
      "mergedAt" => "2027-01-02T00:00:00Z",
      "mergeCommit" => %{"oid" => @merge_sha},
      "headRefOid" => @candidate,
      "baseRefName" => "main",
      "statusCheckRollup" => [
        %{"name" => "Repository quality", "status" => "COMPLETED", "conclusion" => "SUCCESS"}
      ],
      "latestReviews" => [%{"state" => "APPROVED", "commit" => %{"oid" => @candidate}}]
    }
  end

  test "syncing GitHub evidence verifies a quest with accepted criteria", c do
    {:ok, _state, :accepted} =
      FactoryQuestRecord.accept_criterion!(c.root, "first", "operator:austin")

    {:ok, quest, results} = FactoryQuestAdapter.sync!(c.root, pr: merged_pr())

    assert Enum.map(results, &elem(&1, 0)) == [
             "check.completed",
             "review.accepted",
             "merge.observed"
           ]

    assert quest["status"] == "verified"
    assert quest["missing"] == []

    # Re-syncing is idempotent: no new observations, no duplicates.
    {:ok, quest, results} = FactoryQuestAdapter.sync!(c.root, pr: merged_pr())
    assert results == []
    assert quest["duplicates"] == 0
    assert quest["status"] == "verified"
  end

  test "a moved PR head is refused instead of re-pinned", c do
    pr = %{merged_pr() | "headRefOid" => String.duplicate("d", 40)}

    assert_raise RuntimeError, ~r/not the pinned candidate/, fn ->
      FactoryQuestAdapter.sync!(c.root, pr: pr)
    end
  end

  test "an open PR records only the checks that completed", c do
    pr = %{
      merged_pr()
      | "state" => "OPEN",
        "mergedAt" => nil,
        "mergeCommit" => nil,
        "latestReviews" => []
    }

    {:ok, quest, results} = FactoryQuestAdapter.sync!(c.root, pr: pr)
    assert Enum.map(results, &elem(&1, 0)) == ["check.completed"]
    assert quest["status"] == "unverified"
    assert "merge.observed" in quest["missing"]
  end

  test "sync without an attached quest raises", %{root: root} do
    File.rm!(Path.join(root, "run-state.json"))

    FactoryRunState.create!(root, %{
      "issue_id" => @issue_id,
      "issue_key" => "AS-1",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => String.duplicate("c", 40)
    })

    assert_raise RuntimeError, ~r/No quest attached/, fn ->
      FactoryQuestAdapter.sync!(root, pr: merged_pr())
    end
  end
end
