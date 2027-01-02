Code.require_file("factory_quest_record.exs", __DIR__)
ExUnit.start()

defmodule FactoryQuestRecordTest do
  use ExUnit.Case, async: true

  @issue_id "11111111-1111-1111-1111-111111111111"
  @base String.duplicate("a", 40)

  setup do
    base =
      Path.join(System.tmp_dir!(), "factory-quest-record-#{System.unique_integer([:positive])}")

    root = Path.join([base, "queue", "runs", "AS-1-0123456789abcdef"])
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(base) end)

    FactoryRunState.create!(root, %{
      "issue_id" => @issue_id,
      "issue_key" => "AS-1",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => @base
    })

    spec = %{
      "issue_id" => @issue_id,
      "criteria_revision" => "crit-v1",
      "required_criteria" => ["first", "second"],
      "policy_version" => "factory-outcome@1",
      "repository_id" => "123456",
      "pr_number" => 42,
      "base_ref" => "main",
      "candidate_sha" => @base,
      "required_checks" => [%{"workflow" => "Quality", "job" => "Repository quality"}]
    }

    spec_path = Path.join(base, "spec.json")
    File.write!(spec_path, JSON.encode!(spec))
    %{root: root, spec_path: spec_path, spec: spec}
  end

  test "attach creates a quest pinned to the selected run", c do
    state = FactoryQuestRecord.attach!(c.root, c.spec_path)
    assert state["quest"]["outcome"]["id"] == "linear:#{@issue_id}"
    assert state["quest"]["status"] == "unverified"

    # Idempotent for the same outcome.
    assert FactoryQuestRecord.attach!(c.root, c.spec_path)["quest"] == state["quest"]
  end

  test "a spec for another issue is rejected", c do
    File.write!(
      c.spec_path,
      JSON.encode!(%{c.spec | "issue_id" => "22222222-2222-2222-2222-222222222222"})
    )

    assert_raise RuntimeError, ~r/must match the selected run/, fn ->
      FactoryQuestRecord.attach!(c.root, c.spec_path)
    end
  end

  test "operator acceptance is recorded once and replays as a duplicate", c do
    FactoryQuestRecord.attach!(c.root, c.spec_path)

    assert {:ok, state, :accepted} =
             FactoryQuestRecord.accept_criterion!(c.root, "first", "operator:austin")

    assert state["quest"]["accepted"] == 1
    assert "criterion:first" not in state["quest"]["missing"]

    assert {:ok, _state, :duplicate} =
             FactoryQuestRecord.accept_criterion!(c.root, "first", "operator:austin")
  end

  test "workers cannot accept criteria and unknown criteria are rejected", c do
    FactoryQuestRecord.attach!(c.root, c.spec_path)

    assert_raise RuntimeError, ~r/operator identity/, fn ->
      FactoryQuestRecord.accept_criterion!(c.root, "first", "worker-0123456789abcdef")
    end

    assert {:error, :unknown_criterion} =
             FactoryQuestRecord.accept_criterion!(c.root, "nope", "operator:austin")
  end

  test "acceptance without an attached quest is an error, not a guess", c do
    assert {:error, :no_quest} =
             FactoryQuestRecord.accept_criterion!(c.root, "first", "operator:austin")
  end

  test "operator review acceptance is recorded once and rejects workers", c do
    FactoryQuestRecord.attach!(c.root, c.spec_path)

    assert {:ok, state, :accepted} = FactoryQuestRecord.review!(c.root, "operator:austin")

    assert state["quest"]["missing"] == [
             "criterion:first",
             "criterion:second",
             "check:Quality:Repository quality",
             "merge.observed"
           ]

    assert {:ok, _state, :duplicate} = FactoryQuestRecord.review!(c.root, "operator:austin")

    assert_raise RuntimeError, ~r/operator identity/, fn ->
      FactoryQuestRecord.review!(c.root, "worker:1234")
    end
  end
end
