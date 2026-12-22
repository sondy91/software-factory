System.put_env("PUSH_BROKER_TEST", "1")
Code.require_file("push_broker.exs", __DIR__)
ExUnit.start()

defmodule PushBrokerTest do
  use ExUnit.Case, async: false

  @issue "11111111-1111-1111-1111-111111111111"
  @sha String.duplicate("a", 40)

  setup do
    %{
      policy: %{
        socket: "/tmp/broker-test.sock",
        repo: "owner/repo",
        run_id: "run-1",
        issue_id: @issue,
        base: "main"
      }
    }
  end

  defp request(overrides \\ %{}) do
    Map.merge(
      %{
        "operation" => "push",
        "request_id" => "req-0001",
        "run_id" => "run-1",
        "issue_id" => @issue,
        "repo" => "owner/repo",
        "base" => "main",
        "branch" => "factory-eval/#{@issue}",
        "sha" => @sha,
        "expires_at" => System.system_time(:second) + 300
      },
      overrides
    )
  end

  test "accepts a well-formed push request", c do
    assert :ok = PushBroker.validate(request(), c.policy)
  end

  test "rejects wrong run, repo, branch, base, and expired requests", c do
    assert {:error, "run_id mismatch"} =
             PushBroker.validate(request(%{"run_id" => "run-2"}), c.policy)

    assert {:error, "repo mismatch"} =
             PushBroker.validate(request(%{"repo" => "other/repo"}), c.policy)

    assert {:error, "branch not allowed"} =
             PushBroker.validate(request(%{"branch" => "main"}), c.policy)

    assert {:error, "branch not allowed"} =
             PushBroker.validate(request(%{"branch" => "feature/x"}), c.policy)

    assert {:error, "base mismatch"} =
             PushBroker.validate(request(%{"base" => "develop"}), c.policy)

    assert {:error, "expired"} = PushBroker.validate(request(%{"expires_at" => 1}), c.policy)
  end

  test "rejects replayed request ids", c do
    runner = fn {:push, _req} -> {:ok, %{"branch" => "factory-eval/#{@issue}", "sha" => @sha}} end
    assert {:ok, _, seen} = PushBroker.handle(request(), c.policy, MapSet.new(), runner)
    assert {:error, "replay", _} = PushBroker.handle(request(), c.policy, seen, runner)
  end

  test "host runner pushes a local branch to a local bare remote", c do
    root = Path.join(System.tmp_dir!(), "broker-push-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    bare = Path.join(root, "bare.git")
    work = Path.join(root, "work")
    git = fn args -> {_, 0} = System.cmd("git", args, stderr_to_stdout: true) end
    git.(["init", "-q", "--bare", bare])
    git.(["init", "-q", work])
    git.(["-C", work, "config", "user.name", "Test"])
    git.(["-C", work, "config", "user.email", "test@example.com"])
    File.write!(Path.join(work, "f.txt"), "base\n")
    git.(["-C", work, "add", "."])
    git.(["-C", work, "commit", "-qm", "chore: baseline"])
    git.(["-C", work, "remote", "add", "origin", bare])
    git.(["-C", work, "switch", "-qc", "factory-eval/#{@issue}"])
    File.write!(Path.join(work, "f.txt"), "changed\n")
    git.(["-C", work, "add", "f.txt"])
    git.(["-C", work, "commit", "-qm", "fix: update f value"])

    sha =
      String.trim(
        System.cmd("git", ["-C", work, "rev-parse", "HEAD"], stderr_to_stdout: true)
        |> elem(0)
      )

    assert {:ok, result} = PushBroker.host_runner(work).({:push, request(%{"sha" => sha})})
    assert result["sha"] == sha

    assert {_, 0} =
             System.cmd("git", ["--git-dir=#{bare}", "rev-parse", "--verify", sha],
               stderr_to_stdout: true
             )
  end
end
