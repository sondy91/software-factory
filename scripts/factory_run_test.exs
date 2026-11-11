System.put_env("FACTORY_RUN_TEST", "1")
Code.require_file("factory_run.exs", __DIR__)
ExUnit.start()

defmodule FactoryRunTest do
  use ExUnit.Case, async: false
  @issue "11111111-1111-1111-1111-111111111111"

  setup do
    root = Path.join(System.tmp_dir!(), "factory-run-#{System.unique_integer([:positive])}")
    workspace = Path.join([root, "work", "AS-999"])
    File.mkdir_p!(workspace)
    on_exit(fn -> File.rm_rf!(root) end)
    git(workspace, ["init", "-q"])
    git(workspace, ["config", "user.name", "Test"])
    git(workspace, ["config", "user.email", "test@example.com"])
    File.write!(Path.join(workspace, "package.json"), ~s({"scripts":{"qa":"exit 0"}}))
    File.write!(Path.join(workspace, "task"), "before\n")
    git(workspace, ["add", "."])
    git(workspace, ["commit", "-qm", "chore: baseline"])
    base = String.trim(git(workspace, ["rev-parse", "HEAD"]))
    git(workspace, ["switch", "-qc", "factory-eval/#{@issue}"])
    File.write!(Path.join(workspace, "task"), "after\n")
    File.write!(Path.join(workspace, ".git/info/exclude"), "/.factory-worker-report.json\n")

    state = %{
      "issue_id" => @issue,
      "issue_key" => "AS-999",
      "issue_url" => "https://linear.app/austins-personal-workspace/issue/AS-999/task",
      "repo" => "owner/repo",
      "base" => "main",
      "base_sha" => base,
      "scratch" => Path.join(root, "scratch"),
      "work" => Path.join(root, "work"),
      "workspace" => workspace
    }

    report = %{
      "issue" => "AS-999",
      "status" => "ready",
      "summary" => "Changed task",
      "tests" => "QA passed",
      "improvement" => "none"
    }

    File.write!(Path.join(root, "run.json"), JSON.encode!(state))

    File.write!(
      Path.join([root, "work", ".factory-outcome.json"]),
      JSON.encode!(%{issue_id: @issue, outcome: "finished"})
    )

    File.write!(Path.join(workspace, ".factory-worker-report.json"), JSON.encode!(report))
    %{root: root, workspace: workspace, report: report}
  end

  test "preserves a bounded report and gates commit and publication", c do
    {diff, digest} = FactoryRun.snapshot!(c.root)
    assert diff =~ "after"
    assert File.regular?(Path.join(c.root, "report.json"))

    assert_raise RuntimeError, ~r/reviewed hash/, fn ->
      FactoryRun.commit!(c.root, String.duplicate("0", 64), "docs: update")
    end

    commit = FactoryRun.commit!(c.root, digest, "docs: update")
    assert String.trim(git(c.workspace, ["rev-parse", "HEAD"])) == commit
    {plan, _} = FactoryRun.publication!(c.root, "QA passed")
    assert plan.commit == commit

    assert_raise RuntimeError, ~r/Commit record exists/, fn ->
      FactoryRun.commit!(c.root, digest, "docs: update")
    end
  end

  test "fails closed on missing, malformed, sensitive or symlink reports", c do
    path = Path.join(c.workspace, ".factory-worker-report.json")
    File.rm!(path)
    assert_raise RuntimeError, ~r/Missing/, fn -> FactoryRun.snapshot!(c.root) end
    File.write!(path, "not json")
    assert_raise RuntimeError, ~r/Invalid JSON/, fn -> FactoryRun.snapshot!(c.root) end
    File.write!(path, JSON.encode!(%{c.report | "summary" => "token lin_api_abcdef"}))
    assert_raise RuntimeError, ~r/sensitive-looking/, fn -> FactoryRun.snapshot!(c.root) end
    File.rm!(path)
    File.ln_s!("/etc/passwd", path)
    assert_raise RuntimeError, ~r/unsafe/, fn -> FactoryRun.snapshot!(c.root) end
  end

  test "blocked report is retained but cannot advance", c do
    path = Path.join(c.workspace, ".factory-worker-report.json")

    File.write!(
      path,
      JSON.encode!(%{c.report | "status" => "blocked", "improvement" => "Need operator input"})
    )

    assert_raise RuntimeError, ~r/requested input/, fn -> FactoryRun.snapshot!(c.root) end
    assert File.regular?(Path.join(c.root, "report.json"))
    FactoryRun.resolve!(c.root, "Operator installed dependencies and verified quality checks")
    {_, digest} = FactoryRun.snapshot!(c.root)
    File.write!(Path.join(c.workspace, "task"), "changed after resolution\n")

    assert_raise RuntimeError, ~r/Resolved snapshot changed/, fn ->
      FactoryRun.snapshot!(c.root)
    end

    File.write!(Path.join(c.workspace, "task"), "after\n")
    assert FactoryRun.commit!(c.root, digest, "docs: update")
    assert {_plan, _} = FactoryRun.publication!(c.root, "QA passed")
  end

  test "rejects a missing outcome and tampered run paths", c do
    lock = Path.join([c.root, "work", ".controller-lock"])
    File.mkdir!(lock)
    assert_raise RuntimeError, ~r/Controller lock exists/, fn -> FactoryRun.snapshot!(c.root) end
    File.rmdir!(lock)
    File.rm!(Path.join([c.root, "work", ".factory-outcome.json"]))
    assert_raise RuntimeError, ~r/Missing/, fn -> FactoryRun.snapshot!(c.root) end
    state = JSON.decode!(File.read!(Path.join(c.root, "run.json")))
    File.write!(Path.join(c.root, "run.json"), JSON.encode!(%{state | "issue_key" => "../other"}))
    assert_raise RuntimeError, ~r/identity/, fn -> FactoryRun.snapshot!(c.root) end
  end

  test "supervisor handles completion and deadline without publishing" do
    assert FactoryRun.supervise!(System.find_executable("sh"), ["-c", "exit 0"], 2_000) == 0
    assert FactoryRun.supervise!(System.find_executable("sh"), ["-c", "exit 7"], 2_000) == 7

    assert_raise RuntimeError, ~r/deadline exceeded/, fn ->
      FactoryRun.supervise!(System.find_executable("sh"), ["-c", "exec sleep 2"], 100)
    end
  end

  test "supervisor preserves controller output in a private file", c do
    path = Path.join(c.root, "controller-output.log")

    assert FactoryRun.supervise!(
             System.find_executable("sh"),
             ["-c", "printf controller-output; exit 3"],
             2_000,
             path
           ) == 3

    assert File.read!(path) == "controller-output"
    assert Bitwise.band(File.stat!(path).mode, 0o777) == 0o600
  end

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end
