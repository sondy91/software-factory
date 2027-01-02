Code.require_file("factory_launch.exs", __DIR__)
ExUnit.start()

defmodule FactoryLaunchTest do
  use ExUnit.Case, async: true

  @issue_id "11111111-1111-1111-1111-111111111111"
  @base String.duplicate("a", 40)

  setup do
    base = Path.join(System.tmp_dir!(), "factory-launch-#{System.unique_integer([:positive])}")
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

    %{root: root, workers: FactoryLaunch.workers_dir(root)}
  end

  defp confirm(root, model \\ "gpt-6.1-terra", provider \\ "openai") do
    File.write!(
      Path.join(root, "launch-confirmation.json"),
      JSON.encode!(%{
        "harness" => "codex",
        "model" => model,
        "provider" => provider,
        "permission_profile" => "factory",
        "observed_at" => "2027-01-01T00:00:00Z"
      })
    )
  end

  test "records an attempt and assignment only from observed launch evidence", c do
    confirm(c.root)
    state = FactoryLaunch.record!(c.root, "finished")

    assert state["status"] == "delivering"
    [attempt] = state["attempts"]
    assert attempt["status"] == "finished"
    assert attempt["base_sha"] == @base
    assert attempt["worker"]["worker_id"] == FactoryLaunch.worker_id_for(@issue_id)
    assert attempt["worker"]["assignment"]["model"] == "gpt-6.1-terra"
    assert attempt["worker"]["assignment"]["provider"] == "openai"
    assert attempt["worker"]["assignment"]["source"] == "dispatch"

    {:ok, profile} = FactoryWorkerIdentity.load(c.workers, attempt["worker"]["worker_id"])
    assert length(profile["assignments"]) == 1
  end

  test "replaying the same confirmation does not duplicate the attempt", c do
    confirm(c.root)
    FactoryLaunch.record!(c.root, "finished")
    state = FactoryLaunch.record!(c.root, "finished")

    assert length(state["attempts"]) == 1

    {:ok, profile} = FactoryWorkerIdentity.load(c.workers, FactoryLaunch.worker_id_for(@issue_id))
    assert length(profile["assignments"]) == 1
  end

  test "a second observed launch adds a second assignment for the same worker", c do
    confirm(c.root)
    FactoryLaunch.record!(c.root, "blocked")
    confirm(c.root, "glimmer1.5:30b-128k", "local")
    state = FactoryLaunch.record!(c.root, "finished")

    assert length(state["attempts"]) == 2

    assert Enum.map(state["attempts"], & &1["worker"]["worker_id"]) |> Enum.uniq() |> length() ==
             1

    assert Enum.map(state["attempts"], & &1["worker"]["assignment"]["model"]) ==
             ["gpt-6.1-terra", "glimmer1.5:30b-128k"]
  end

  test "missing or invalid confirmation raises instead of fabricating an attempt", c do
    assert_raise RuntimeError, ~r/missing/, fn -> FactoryLaunch.record!(c.root, "finished") end

    File.write!(Path.join(c.root, "launch-confirmation.json"), "not json")

    assert_raise RuntimeError, ~r/not valid JSON/, fn ->
      FactoryLaunch.record!(c.root, "finished")
    end

    confirm(c.root)

    File.write!(
      Path.join(c.root, "launch-confirmation.json"),
      JSON.encode!(%{
        "harness" => "codex",
        "model" => "gpt-6.1-terra",
        "provider" => "attacker",
        "permission_profile" => "factory",
        "observed_at" => "2027-01-01T00:00:00Z"
      })
    )

    assert_raise RuntimeError, ~r/invalid/, fn -> FactoryLaunch.record!(c.root, "finished") end

    {:ok, state} = FactoryRunState.load(c.root)
    assert state["attempts"] == []
  end
end
