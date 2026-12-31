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

  test "container dispatch fails before creating a run or invoking external tools" do
    root =
      Path.join(System.tmp_dir!(), "disabled-container-#{System.unique_integer([:positive])}")

    assert_raise RuntimeError, ~r/Container dispatch disabled/, fn ->
      FactoryRun.start_container!(%{root: root})
    end

    refute File.exists?(root)
  end

  test "container dispatch script fails before inspecting arguments" do
    script = Path.join(__DIR__, "container_dispatch.sh")
    {output, status} = System.cmd("bash", [script], stderr_to_stdout: true)
    assert status == 1
    assert output =~ "Container dispatch disabled"
  end

  test "worker report validation binds the issue and rejects malformed or sensitive fields", c do
    assert FactoryRun.validate_worker_report!(c.report, "AS-999") == c.report

    for invalid <- [
          Map.put(c.report, "issue", "AS-998"),
          Map.put(c.report, "status", "finished"),
          Map.put(c.report, "summary", "ghp_synthetic"),
          Map.put(c.report, "extra", "unexpected")
        ] do
      assert_raise RuntimeError, ~r/Worker report is malformed/, fn ->
        FactoryRun.validate_worker_report!(invalid, "AS-999")
      end
    end
  end

  test "existing container runs are fenced before review and publication gates", c do
    path = Path.join(c.root, "run.json")
    state = JSON.decode!(File.read!(path)) |> Map.put("container", true)
    File.write!(path, JSON.encode!(state))

    assert_raise RuntimeError, ~r/Container adoption disabled/, fn ->
      FactoryRun.validate_run!(c.root)
    end

    assert_raise RuntimeError, ~r/Container adoption disabled/, fn ->
      FactoryRun.publication!(c.root, "fixture evidence")
    end

    assert_raise RuntimeError, ~r/Container adoption disabled/, fn ->
      FactoryRun.sync_review!(c.root, %{})
    end
  end

  test "existing mirror runs are refused at every delivery gate", c do
    path = Path.join(c.root, "run.json")
    state = JSON.decode!(File.read!(path)) |> Map.put("mirror", "/tmp/factory-mirror")
    File.write!(path, JSON.encode!(state))

    for gate <- [
          fn -> FactoryRun.snapshot!(c.root) end,
          fn -> FactoryRun.commit!(c.root, String.duplicate("0", 64), "fix: update") end,
          fn -> FactoryRun.publication!(c.root, "fixture evidence") end,
          fn -> FactoryRun.sync_review!(c.root, %{}) end
        ] do
      assert_raise RuntimeError, ~r/Mirror adoption retired/, gate
    end

    refute File.read!(Path.join(__DIR__, "../eval/WORKFLOW.md")) =~ "FACTORY_EVAL_MIRROR"
  end

  test "a failed independent review check withholds promotion approval", c do
    plan = %{
      repo: "sondy91/software-factory",
      base: "main",
      base_sha: String.duplicate("a", 40),
      commit: String.duplicate("b", 40)
    }

    promote = fn _plan, approval ->
      send(self(), {:promote, approval})
      :pending
    end

    output =
      ExUnit.CaptureIO.capture_io(fn ->
        with_env([{"LINEAR_API_KEY", nil}], fn ->
          FactoryRun.sync_review!(c.root, plan, 24, String.duplicate("c", 64), promote)
        end)
      end)

    assert output =~ "pending independent review"
    assert_received {:promote, nil}
    refute_received {:promote, _}
  end

  test "publication evidence and approval are remembered for later steps", c do
    {_, digest} = FactoryRun.snapshot!(c.root)
    commit = FactoryRun.commit!(c.root, digest, "docs: update")
    {plan, approval} = FactoryRun.save_publication!(c.root, "QA passed")

    assert FactoryRun.saved_publication(c.root) == %{
             "evidence" => "QA passed",
             "approval" => approval,
             "commit" => commit
           }

    assert FactoryRun.publication!(c.root, nil) == {plan, approval}
    assert FactoryRun.save_publication!(c.root, nil) == {plan, approval}
    assert FactoryRun.saved_publication(c.root)["evidence"] == "QA passed"
  end

  test "codex_home! defaults to ~/.software-factory/codex and preserves an explicit home" do
    home = Path.join(System.tmp_dir!(), "codex-home-#{System.unique_integer([:positive])}")
    default = Path.join([home, ".software-factory", "codex"])
    custom = Path.join([home, "custom-codex"])
    File.mkdir_p!(default)
    File.mkdir_p!(custom)
    on_exit(fn -> File.rm_rf!(home) end)

    with_env([{"HOME", home}, {"CODEX_HOME", nil}], fn ->
      assert FactoryRun.codex_home!() == default
      assert System.get_env("CODEX_HOME") == default
    end)

    with_env([{"HOME", home}, {"CODEX_HOME", custom}], fn ->
      assert FactoryRun.codex_home!() == custom
    end)
  end

  test "codex_home! rejects ~/.codex, missing homes, and missing HOME" do
    home = Path.join(System.tmp_dir!(), "codex-home-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(home, ".codex"))
    on_exit(fn -> File.rm_rf!(home) end)

    with_env([{"HOME", home}, {"CODEX_HOME", Path.join(home, ".codex")}], fn ->
      assert_raise RuntimeError, ~r/Do not use ~\/\.codex/, fn -> FactoryRun.codex_home!() end
    end)

    with_env([{"HOME", home}, {"CODEX_HOME", nil}], fn ->
      assert_raise RuntimeError, ~r/dedicated CODEX_HOME/, fn -> FactoryRun.codex_home!() end
    end)

    with_env([{"HOME", nil}, {"CODEX_HOME", nil}], fn ->
      assert_raise RuntimeError, ~r/HOME is required/, fn -> FactoryRun.codex_home!() end
    end)
  end

  defp with_env(pairs, fun) do
    saved = Map.new(pairs, fn {key, _} -> {key, System.get_env(key)} end)

    Enum.each(pairs, fn
      {key, nil} -> System.delete_env(key)
      {key, value} -> System.put_env(key, value)
    end)

    try do
      fun.()
    after
      Enum.each(saved, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end
  end

  test "actual handoff preserves exact access request and opens operator session", c do
    run = :crypto.hash(:sha256, c.root) |> Base.encode16(case: :lower)

    r = %{
      "id" => "base",
      "run" => run,
      "operation" => "read",
      "target" => "run.base_sha",
      "reason" => "Compare base",
      "evidence" => "Worker needs selected revision",
      "expires_at" => System.system_time(:second) + 120
    }

    path = Path.join(c.workspace, ".factory-worker-access.json")
    File.write!(path, JSON.encode!(r))
    assert FactoryRun.review!(c.root)["access_request"] == r
    saved = JSON.decode!(File.read!(Path.join(c.root, "operator-review.json")))
    assert saved["access_request"] == r
    {:ok, pid} = FactoryRun.access_session!(c.root)
    assert :ok = WorkerAccess.decide(pid, saved["access_request"], :approve)
    assert {:ok, %{base_sha: _}} = WorkerAccess.execute(pid, r)
    File.write!(path, JSON.encode!(%{r | "reason" => "changed"}))
    assert_raise RuntimeError, ~r/Saved review differs/, fn -> FactoryRun.review!(c.root) end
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

  test "tidied local model reports pass validation and keep the original", c do
    path = Path.join(c.workspace, ".factory-worker-report.json")
    tests = [%{"command" => "npm run qa", "result" => "passed"}, "git diff clean"]
    report = %{c.report | "tests" => tests, "summary" => "Changed\ntask", "improvement" => nil}

    File.write!(path, JSON.encode!(%{report | "tests" => ["token lin_api_abcdef"]}))
    FactoryModels.tidy_report(c.root, c.workspace)
    assert_raise RuntimeError, ~r/sensitive-looking/, fn -> FactoryRun.snapshot!(c.root) end

    File.write!(path, JSON.encode!(report))
    FactoryModels.tidy_report(c.root, c.workspace)
    {_, saved} = FactoryRun.validate_run!(c.root)
    assert saved["tests"] == "command: npm run qa, result: passed; git diff clean"
    assert saved["summary"] == "Changed task"
    assert saved["improvement"] == "none"
    assert JSON.decode!(File.read!(path)) == saved
    assert JSON.decode!(File.read!(Path.join(c.root, "report.raw.json"))) == report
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

    for _ <- 1..50 do
      assert FactoryRun.supervise!(System.find_executable("sh"), ["-c", "exit 0"], 2_000) == 0
    end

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

  test "Hex staging hands an offline cache from the fresh checkout to the supervised worker", c do
    scratch = Path.join(c.root, "scratch")
    File.mkdir_p!(Path.join(scratch, "console"))
    File.write!(Path.join([scratch, "console", "mix.lock"]), "locked")
    bundle = Path.join(c.root, "hex-intake")
    log = Path.join(c.root, "hex-env.log")

    stage = fn lock, path ->
      assert path == bundle
      assert lock == Path.join([scratch, "console", "mix.lock"])
      assert File.read!(lock) == "locked"
      :ok
    end

    assert [] == FactoryHexIntake.worker_env!(scratch, c.root, nil, stage)
    env = FactoryHexIntake.worker_env!(scratch, c.root, "console", stage)

    assert 0 ==
             FactoryRun.supervise!(
               System.find_executable("sh"),
               ["-c", ~s|printf '%s\\n' "$HEX_OFFLINE" "$HEX_HOME" "$FACTORY_EVAL_HEX_PROJECT"|],
               2_000,
               log,
               env
             )

    assert ["1", Path.join(bundle, "hex"), "console"] ==
             log |> File.read!() |> String.split("\n", trim: true)

    File.ln_s!(c.workspace, Path.join(scratch, "link"))

    for path <- ["../console", "/console", "link"] do
      assert_raise RuntimeError, fn ->
        FactoryHexIntake.worker_env!(scratch, c.root, path, fn _, _ ->
          flunk("unsafe lock path")
        end)
      end
    end
  end

  test "review preserves classified proposals without advancing a failed run", c do
    File.rm!(Path.join([c.root, "work", ".factory-outcome.json"]))

    lock = Path.join([c.root, "work", ".controller-lock"])
    File.mkdir!(lock)
    assert_raise RuntimeError, ~r/Controller lock exists/, fn -> FactoryRun.review!(c.root) end
    File.rmdir!(lock)

    proposals =
      for category <- ~w(quality_failure access_request improvement_suggestion) do
        %{
          "category" => category,
          "observation" => "Observed problem",
          "impact" => "Validation delayed",
          "evidence" => "Local check exited 1",
          "remedy" => "Operator to investigate; cause uncertain"
        }
      end

    path = Path.join(c.workspace, ".factory-worker-proposals.json")
    File.write!(path, JSON.encode!(%{"issue" => "AS-999", "proposals" => proposals}))
    review = FactoryRun.review!(c.root)
    assert review["issue_id"] == @issue

    assert review["run"] ==
             :crypto.hash(:sha256, Path.expand(c.root)) |> Base.encode16(case: :lower)

    assert review["proposals"] == proposals
    assert FactoryRun.review!(c.root) == review
    saved = Path.join(c.root, "operator-review.json")
    assert JSON.decode!(File.read!(saved)) == review
    assert Bitwise.band(File.stat!(saved).mode, 0o777) == 0o600

    for record <- ~w(resolution.json commit.json publication.json) do
      refute File.exists?(Path.join(c.root, record))
    end

    assert String.trim(git(c.workspace, ["rev-parse", "HEAD"])) ==
             JSON.decode!(File.read!(Path.join(c.root, "run.json")))["base_sha"]
  end

  test "missing proposals preserve legacy uncertainty without inferring a category", c do
    review = FactoryRun.review!(c.root)
    assert review["proposals"] == []
    assert review["classification"] == "not supplied"
    assert review["report"] == c.report
  end

  test "invalid proposals never become an operator review record", c do
    path = Path.join(c.workspace, ".factory-worker-proposals.json")

    for content <- [
          "not json",
          "[]",
          JSON.encode!(%{"issue" => "AS-999", "proposals" => [%{}]}),
          JSON.encode!(%{"issue" => "AS-999", "proposals" => "lin_api_example"})
        ] do
      File.write!(path, content)
      assert_raise RuntimeError, fn -> FactoryRun.review!(c.root) end
      refute File.exists?(Path.join(c.root, "operator-review.json"))
    end

    entry = %{
      "category" => "access_request",
      "observation" => "Denied",
      "impact" => "Delayed",
      "evidence" => "bearer example",
      "remedy" => "Review"
    }

    File.write!(path, JSON.encode!(%{"issue" => "AS-999", "proposals" => [entry]}))
    assert_raise RuntimeError, ~r/sensitive-looking/, fn -> FactoryRun.review!(c.root) end
    refute File.exists?(Path.join(c.root, "operator-review.json"))
    File.rm!(path)
    File.ln_s!(Path.join(c.root, "run.json"), path)
    assert_raise RuntimeError, ~r/unsafe/, fn -> FactoryRun.review!(c.root) end
  end

  test "review rejects proposal limits, identity mismatches and control characters", c do
    path = Path.join(c.workspace, ".factory-worker-proposals.json")

    entry = %{
      "category" => "improvement_suggestion",
      "observation" => "Slow check",
      "impact" => "Delay",
      "evidence" => "Measured locally",
      "remedy" => "Investigate"
    }

    objects = [
      %{"issue" => "AS-1", "proposals" => [entry]},
      %{"issue" => "AS-999", "proposals" => List.duplicate(entry, 11)},
      %{"issue" => "AS-999", "proposals" => [%{entry | "category" => "execute"}]},
      %{"issue" => "AS-999", "proposals" => [%{entry | "impact" => ""}]},
      %{"issue" => "AS-999", "proposals" => [%{entry | "remedy" => String.duplicate("x", 1001)}]},
      %{"issue" => "AS-999", "proposals" => [%{entry | "evidence" => "hidden\nline"}]}
    ]

    for object <- objects do
      File.write!(path, JSON.encode!(object))
      assert_raise RuntimeError, fn -> FactoryRun.review!(c.root) end
      refute File.exists?(Path.join(c.root, "operator-review.json"))
    end

    File.write!(path, String.duplicate("x", 16_385))
    assert_raise RuntimeError, ~r/oversized/, fn -> FactoryRun.review!(c.root) end
  end

  test "saved review is immutable and never follows symlinks", c do
    FactoryRun.review!(c.root)
    path = Path.join(c.root, "operator-review.json")
    File.write!(path, "{}")
    assert_raise RuntimeError, ~r/Saved review differs/, fn -> FactoryRun.review!(c.root) end
    File.rm!(path)
    File.ln_s!(Path.join(c.root, "run.json"), path)
    assert_raise RuntimeError, ~r/Unsafe operator review/, fn -> FactoryRun.review!(c.root) end
  end

  test "legacy saved reviews remain usable without inventing a saved outcome", c do
    review = FactoryRun.review!(c.root)
    legacy = Map.delete(review, "worker_outcome")
    path = Path.join(c.root, "operator-review.json")
    File.write!(path, JSON.encode!(legacy))
    assert FactoryRun.review!(c.root) == legacy
    assert {_, _} = FactoryRun.snapshot!(c.root)
    assert JSON.decode!(File.read!(path)) == legacy
    older = Map.delete(legacy, "access_request")
    File.write!(path, JSON.encode!(older))
    assert FactoryRun.review!(c.root) == older
    assert {_, _} = FactoryRun.snapshot!(c.root)
  end

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end

defmodule WorkerAccessHandoffTest do
  use ExUnit.Case, async: true

  setup do
    root = Path.join(System.tmp_dir!(), "access-handoff-#{System.unique_integer([:positive])}")
    workspace = Path.join(root, "worker")
    File.mkdir_p!(workspace)
    File.write!(Path.join(root, "run.json"), JSON.encode!(%{base_sha: String.duplicate("a", 40)}))
    run = :crypto.hash(:sha256, root) |> Base.encode16(case: :lower)

    r = %{
      "id" => "one",
      "run" => run,
      "operation" => "read",
      "target" => "run.base_sha",
      "reason" => "Verify approved base",
      "evidence" => "Need controller base revision",
      "expires_at" => System.system_time(:second) + 120
    }

    File.write!(Path.join(workspace, ".factory-worker-access.json"), JSON.encode!(r))
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root, workspace: workspace, run: run, r: r}
  end

  test "worker intake, operator identity, fixed read and replay fence", c do
    assert WorkerAccess.intake!(c.workspace, c.run) == c.r
    {:ok, pid} = WorkerAccess.start_link(c.root, c.r)
    assert {:error, :not_approved} = WorkerAccess.execute(pid, c.r)

    assert {:error, :not_operator} =
             Task.async(fn -> WorkerAccess.decide(pid, c.r, :approve) end) |> Task.await()

    assert {:error, :not_operator} =
             Task.async(fn -> GenServer.call(pid, {:execute, c.r}) end) |> Task.await()

    assert :ok = WorkerAccess.decide(pid, c.r, :approve)
    assert {:ok, %{base_sha: sha}} = WorkerAccess.execute(pid, c.r)
    assert sha == String.duplicate("a", 40)
    assert {:error, :not_approved} = WorkerAccess.execute(pid, c.r)
    GenServer.stop(pid)
    assert {:stop, :reconcile} = WorkerAccess.init({c.root, c.r, self()})
  end

  test "denied and changed approvals cannot execute", c do
    {:ok, pid} = WorkerAccess.start_link(c.root, c.r)
    assert :ok = WorkerAccess.decide(pid, c.r, :deny)
    assert {:error, :not_approved} = WorkerAccess.decide(pid, c.r, :approve)
    assert {:error, :not_approved} = WorkerAccess.execute(pid, c.r)

    assert {:error, :stale_or_changed} =
             WorkerAccess.execute(pid, %{c.r | "evidence" => "changed"})

    assert {:error, :not_approved} = WorkerAccess.execute(pid, c.r)
  end

  test "changed approved request invalidates authority", c do
    {:ok, pid} = WorkerAccess.start_link(c.root, c.r)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    assert {:error, :stale_or_changed} = WorkerAccess.execute(pid, %{c.r | "run" => "other"})
    assert {:error, :not_approved} = WorkerAccess.execute(pid, c.r)
  end

  test "source changes and interruption preserve reconciliation fence", c do
    {:ok, pid} = WorkerAccess.start_link(c.root, c.r)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    File.write!(Path.join(c.root, "run.json"), "{}")
    assert {:error, :reconcile} = WorkerAccess.execute(pid, c.r)
    assert File.read!(Path.join(c.root, "access-session.jsonl")) =~ "uncertain"
    assert {:error, :not_approved} = WorkerAccess.execute(pid, c.r)
    GenServer.stop(pid)
    assert {:stop, :reconcile} = WorkerAccess.init({c.root, c.r, self()})
  end

  test "interrupted approved session never resumes", c do
    {:ok, pid} = WorkerAccess.start_link(c.root, c.r)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    GenServer.stop(pid)
    assert {:stop, :reconcile} = WorkerAccess.init({c.root, c.r, self()})
  end

  test "bounded policy rejects forged scope, run, extra authority, expiry and symlinks", c do
    for r <- [
          nil,
          %{},
          Map.put(c.r, "approved", true),
          %{c.r | "run" => "other"},
          %{c.r | "target" => "/etc/passwd"},
          %{c.r | "operation" => "shell"},
          %{c.r | "expires_at" => 0},
          %{c.r | "expires_at" => System.system_time(:second) + 301},
          %{c.r | "evidence" => String.duplicate("x", 4097)}
        ] do
      refute WorkerAccess.valid?(r, c.run)
    end

    path = Path.join(c.workspace, ".factory-worker-access.json")
    File.write!(path, String.duplicate("x", 16_385))
    assert_raise RuntimeError, fn -> WorkerAccess.intake!(c.workspace, c.run) end
    File.rm!(path)
    File.ln_s!(Path.join(c.root, "run.json"), path)
    assert_raise RuntimeError, fn -> WorkerAccess.intake!(c.workspace, c.run) end
  end

  test "expiry invalidates an approved request", c do
    r = %{c.r | "expires_at" => System.system_time(:second) + 1}
    {:ok, pid} = WorkerAccess.start_link(c.root, r)
    :ok = WorkerAccess.decide(pid, r, :approve)
    Process.sleep(1100)
    assert {:error, :stale_or_changed} = WorkerAccess.execute(pid, r)
  end

  test "intake preserves expired requests for review without authorizing them", c do
    expired = %{c.r | "expires_at" => System.system_time(:second) - 1}
    File.write!(Path.join(c.workspace, ".factory-worker-access.json"), JSON.encode!(expired))
    assert WorkerAccess.intake!(c.workspace, c.run) == expired
    assert {:stop, :invalid_request} = WorkerAccess.init({c.root, expired, self()})
  end

  test "intake rejects obvious secrets and control characters", c do
    path = Path.join(c.workspace, ".factory-worker-access.json")

    for evidence <- ["lin_api_example", "line one\nline two"] do
      File.write!(path, JSON.encode!(%{c.r | "evidence" => evidence}))

      assert_raise RuntimeError, ~r/sensitive-looking/, fn ->
        WorkerAccess.intake!(c.workspace, c.run)
      end
    end
  end
end
