System.put_env("FACTORY_RUN_TEST", "1")
System.put_env("LOCAL_HANDOFF_TEST", "1")
System.put_env("HOSTED_RETURN_TEST", "1")
unless Code.ensure_loaded?(FactoryRun), do: Code.require_file("factory_run.exs", __DIR__)
Code.require_file("local_handoff.exs", __DIR__)
Code.require_file("hosted_return.exs", __DIR__)
ExUnit.start()

# The :live test uses a real hosted Codex session, a dedicated CODEX_HOME
# and live usage readings. It never runs in the simulated suite.
if System.get_env("HOSTED_RETURN_LIVE") != "1" do
  ExUnit.configure(exclude: [:live])
end

defmodule HostedReturnTest do
  use ExUnit.Case, async: false
  @issue "11111111-1111-1111-1111-111111111111"
  @notes Map.new(~w(task changes tests remaining next), &{&1, "fixture step"})

  setup context do
    root = Path.join(System.tmp_dir!(), "hosted-return-#{System.unique_integer([:positive])}")
    work = Path.join(root, "work")
    workspace = Path.join(work, "AS-999")
    File.mkdir_p!(workspace)
    bin = Path.join(root, "bin")
    File.mkdir!(bin)
    env = for key <- ~w(HOME PATH CODEX_HOME), into: %{}, do: {key, System.get_env(key)}
    System.put_env("HOME", root)
    System.put_env("CODEX_HOME", root)
    System.put_env("PATH", bin <> ":" <> env["PATH"])

    on_exit(fn ->
      for {key, value} <- env,
          do: if(value, do: System.put_env(key, value), else: System.delete_env(key))

      unless context[:live], do: File.rm_rf!(root)
    end)

    if context[:live] do
      File.chmod!(root, 0o700)
      IO.puts("Private live proof run: #{root}")
    end

    state = %{
      "issue_id" => @issue,
      "issue_key" => "AS-999",
      "issue_url" => "fixture",
      "repo" => "owner/repo",
      "base" => "main",
      "base_sha" => String.duplicate("a", 40),
      "scratch" => Path.join(root, "scratch"),
      "work" => work,
      "workspace" => workspace
    }

    File.write!(Path.join(root, "run.json"), JSON.encode!(state))

    File.write!(
      Path.join(work, ".factory-outcome.json"),
      JSON.encode!(%{issue_id: @issue, outcome: "blocked", session_id: "native-thread-turn"})
    )

    File.write!(
      Path.join(workspace, ".factory-worker-report.json"),
      JSON.encode!(%{
        issue: "AS-999",
        status: "blocked",
        summary: "Need continuation",
        tests: "pending",
        improvement: "none"
      })
    )

    dispatch =
      Path.join([root, "Library/Application Support/SoftwareFactory/queue/dispatches", @issue])

    File.mkdir_p!(dispatch)

    File.write!(
      dispatch <> "/intent.json",
      JSON.encode!(%{run: root, issue_id: @issue, issue: "AS-999"})
    )

    File.write!(dispatch <> "/outcome.json", JSON.encode!(%{status: "blocked"}))

    git = fn args -> {_, 0} = System.cmd("git", args, cd: workspace) end
    git.(["init", "-q", "-b", "factory-eval/" <> @issue])

    git.([
      "-c",
      "user.name=fixture",
      "-c",
      "user.email=test@example.org",
      "commit",
      "-q",
      "--allow-empty",
      "-m",
      "initial"
    ])

    %{
      root: root,
      workspace: workspace,
      work: work,
      bin: bin,
      dispatch: dispatch,
      path: env["PATH"],
      real_home: env["HOME"]
    }
  end

  defp stub(c, name, body) do
    file = Path.join(c.bin, name)
    File.write!(file, "#!/bin/bash\n" <> body <> "\n")
    File.chmod!(file, 0o700)
  end

  defp usage(opts) do
    now = System.system_time(:second)

    case opts do
      :available ->
        [
          read: fn _ ->
            %{
              "windows" => [%{"used" => 10.0, "resets_at" => now + 3600, "minutes" => 1440}],
              "exhausted" => false
            }
          end,
          now: now
        ]

      :limited ->
        [
          read: fn _ ->
            %{
              "windows" => [%{"used" => 99.0, "resets_at" => now + 3600, "minutes" => 1440}],
              "exhausted" => true
            }
          end,
          now: now
        ]

      :stale ->
        [
          read: fn _ ->
            %{
              "windows" => [%{"used" => 10.0, "resets_at" => now - 10, "minutes" => 1440}],
              "exhausted" => false
            }
          end,
          now: now
        ]

      :unknown ->
        [read: fn _ -> %{"error" => "down"} end, now: now]
    end
  end

  defp run_local_attempt(c) do
    stub(c, "curl", ~s(echo '{"data":[{"id":"fixture-local","loaded":true,"owned_by":"mtplx"}]}'))

    stub(c, "codex", ~S"""
    test -d "$HOME/work/.controller-lock" || exit 4
    printf '%s' "$*" > "$HOME/local-args"
    printf 'local change' > "$HOME/work/AS-999/local-change.txt"
    """)

    LocalHandoff.save(c.root, @notes)
    approved = LocalHandoff.approval(c.root, "mtplx/fixture-local")
    LocalHandoff.decide(c.root, "mtplx/fixture-local", approved, "approve")
    LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
    assert File.regular?(Path.join(c.workspace, "local-change.txt"))
    assert File.regular?(Path.join(c.root, "continuation.json"))

    # Operator reconciliation: stop is proven by the exited launcher, then
    # locks and the retained claim are archived before any hosted return.
    archive = Path.join(c.root, "reconciled-local")
    File.mkdir!(archive)
    File.rename!(Path.join(c.work, ".controller-lock"), Path.join(archive, "controller-lock"))
    gitdir = git_dir(c.workspace)
    File.rename!(Path.join(gitdir, "local-writer.lock"), Path.join(archive, "local-writer.lock"))

    claim =
      Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])

    File.rename!(claim, Path.join(archive, "claim"))
    claim
  end

  defp git_dir(workspace) do
    {out, 0} = System.cmd("git", ["rev-parse", "--absolute-git-dir"], cd: workspace)
    String.trim(out)
  end

  defp hosted_stub(c, result \\ 0) do
    stub(c, "codex", """
    printf '%s\\n' "$*" > "$HOME/hosted-args"
    test -d "$HOME/work/.controller-lock" || exit 4
    [[ ! -e "$HOME/work/AS-999/.git/local-writer.lock" ]] || exit 5
    while [[ $# -gt 0 ]]; do if [[ "$1" == -C ]]; then workspace="$2"; break; fi; shift; done
    printf 'hosted change' > "$workspace/hosted-result"
    exit #{result}
    """)
  end

  test "hosted to local to hosted preserves work with a distinct attempt", c do
    run_local_attempt(c)
    head_before = git_dir_head(c.workspace)
    local_intent_before = File.read!(Path.join(c.root, "continuation.json"))
    local_checkpoint_before = File.read!(Path.join(c.root, "local-handoff.json"))

    assert_raise RuntimeError, ~r/plain summaries/, fn ->
      HostedReturn.save(c.root, Map.put(@notes, "tests", "bearer " <> "fixture-value"))
    end

    refute File.exists?(Path.join(c.root, "hosted-return.json"))

    HostedReturn.save(c.root, @notes)
    saved = File.read!(Path.join(c.root, "hosted-return.json"))
    data = JSON.decode!(saved)
    assert Bitwise.band(File.stat!(Path.join(c.root, "hosted-return.json")).mode, 0o777) == 0o600
    assert data["previous_model"] == "mtplx/fixture-local"
    assert data["previous_attempt"] == JSON.decode!(local_checkpoint_before)["attempt"]
    assert data["return_attempt"] != data["previous_attempt"]
    assert data["base_sha"] == String.duplicate("a", 40)

    approved = HostedReturn.approval(c.root, usage(:available))
    HostedReturn.decide(c.root, approved, "approve", usage(:available))
    hosted_stub(c)
    HostedReturn.start(c.root, approved, usage(:available))

    intent = JSON.decode!(File.read!(Path.join(c.root, "hosted-return-intent.json")))
    assert intent["model"] == "codex"
    assert intent["previous_model"] == "mtplx/fixture-local"
    assert intent["attempt"] == data["return_attempt"]
    assert intent["attempt"] != intent["previous_attempt"]
    assert File.read!(Path.join(c.workspace, "local-change.txt")) == "local change"
    assert File.read!(Path.join(c.workspace, "hosted-result")) == "hosted change"
    assert File.read!(Path.join(c.root, "continuation.json")) == local_intent_before
    assert File.read!(Path.join(c.root, "local-handoff.json")) == local_checkpoint_before
    assert File.read!(Path.join(c.dispatch, "outcome.json")) == ~s({"status":"blocked"})
    refute File.exists?(Path.join(c.root, "commit.json"))
    refute File.exists?(Path.join(c.root, "resolution.json"))
    assert git_dir_head(c.workspace) == head_before
    args = File.read!(Path.join(c.root, "hosted-args"))
    assert args =~ "fixture step"
    assert args =~ "mtplx/fixture-local"
    refute args =~ "--ignore-user-config"

    refute File.exists?(
             Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])
           )

    # Simulated launcher, real validator: evidence must be sanitized and
    # must refuse failed host checks or a changed head.
    evidence = HostedReturn.live_evidence!(c.root, head_before, true)

    assert evidence == %{
             "simulated" => false,
             "issue" => "AS-999",
             "previous_attempt" => JSON.decode!(local_checkpoint_before)["attempt"],
             "return_attempt" => data["return_attempt"],
             "previous_model" => "mtplx/fixture-local",
             "model" => "codex",
             "head" => head_before,
             "base_sha" => String.duplicate("a", 40),
             "host_checks_passed" => true,
             "publication" => "none",
             "duplicate_writer" => false
           }

    refute JSON.encode!(evidence) =~ "fixture step"
    refute JSON.encode!(evidence) =~ c.root

    assert_raise RuntimeError, ~r/Host checks/, fn ->
      HostedReturn.live_evidence!(c.root, head_before, false)
    end

    assert_raise RuntimeError, ~r/evidence mismatch/, fn ->
      HostedReturn.live_evidence!(c.root, String.duplicate("b", 40), true)
    end

    assert HostedReturn.write_live_evidence!(c.root, head_before, true) == evidence

    assert Bitwise.band(File.stat!(Path.join(c.root, "hosted-return-evidence.json")).mode, 0o777) ==
             0o600

    assert_raise File.Error, fn ->
      HostedReturn.write_live_evidence!(c.root, head_before, true)
    end
  end

  defp git_dir_head(workspace) do
    {out, 0} = System.cmd("git", ["rev-parse", "HEAD"], cd: workspace)
    String.trim(out)
  end

  @tag :live
  @tag timeout: 600_000
  test "live hosted return preserves local work and passes host checks", c do
    live_home = System.get_env("HOSTED_RETURN_LIVE_CODEX_HOME")

    unless is_binary(live_home) and String.starts_with?(live_home, "/") and
             File.dir?(live_home) and
             Path.expand(live_home) != Path.join(c.real_home, ".codex"),
           do:
             raise("HOSTED_RETURN_LIVE_CODEX_HOME must name an existing dedicated Codex profile")

    System.put_env("PATH", c.path)
    assert System.find_executable("codex")

    model =
      System.get_env("HOSTED_RETURN_LIVE_LOCAL_MODEL") ||
        raise("Set HOSTED_RETURN_LIVE_LOCAL_MODEL")

    local_notes = %{
      "task" => "Create local-change.txt containing exactly local change",
      "changes" => "No task changes yet",
      "tests" => "No tests run yet",
      "remaining" => "Create local-change.txt only",
      "next" => "Write the requested file and leave it uncommitted"
    }

    LocalHandoff.save(c.root, local_notes)
    local_approval = LocalHandoff.approval(c.root, model)
    LocalHandoff.decide(c.root, model, local_approval, "approve")
    LocalHandoff.start(c.root, model, local_approval)
    assert String.trim(File.read!(Path.join(c.workspace, "local-change.txt"))) == "local change"
    local_bytes = File.read!(Path.join(c.workspace, "local-change.txt"))
    head_before = git_dir_head(c.workspace)
    archive = Path.join(c.root, "reconciled-local")
    File.mkdir!(archive)
    File.rename!(Path.join(c.work, ".controller-lock"), Path.join(archive, "controller-lock"))

    File.rename!(
      Path.join(git_dir(c.workspace), "local-writer.lock"),
      Path.join(archive, "local-writer.lock")
    )

    claim = Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])
    File.rename!(claim, Path.join(archive, "claim"))

    System.put_env("CODEX_HOME", live_home)

    hosted_notes = %{
      "task" => "Complete the disposable handoff proof",
      "changes" => "local-change.txt was created by the local worker",
      "tests" => "Verify local-change.txt still contains local change",
      "remaining" => "Create hosted-result.txt containing exactly hosted change",
      "next" => "Create hosted-result.txt without modifying local-change.txt"
    }

    HostedReturn.save(c.root, hosted_notes)
    approved = HostedReturn.approval(c.root)
    HostedReturn.decide(c.root, approved, "approve")
    HostedReturn.start(c.root, approved)

    assert File.read!(Path.join(c.workspace, "local-change.txt")) == local_bytes
    assert String.trim(File.read!(Path.join(c.workspace, "hosted-result.txt"))) == "hosted change"
    assert File.stat!(Path.join(c.root, "hosted-return-output.jsonl")).size > 0
    {status, 0} = System.cmd("git", ["status", "--porcelain"], cd: c.workspace)
    lines = String.split(status, "\n", trim: true)

    # No staged work and no commit: the hosted change is uncommitted, and
    # something beyond the local change reached the workspace.
    assert lines != []
    assert Enum.all?(lines, &(String.slice(&1, 0, 1) in [" ", "?"]))
    assert Enum.any?(lines, &(not String.ends_with?(&1, "local-change.txt")))

    {_, qa_code} =
      System.cmd("npm", ["run", "qa"], cd: Path.expand("..", __DIR__), stderr_to_stdout: true)

    assert qa_code == 0
    evidence = HostedReturn.write_live_evidence!(c.root, head_before, qa_code == 0)
    assert evidence["simulated"] == false
    assert evidence["model"] == "codex"
    assert evidence["previous_model"] == model
    assert evidence["return_attempt"] != evidence["previous_attempt"]
    assert evidence["head"] == head_before
  end

  test "hosted quota or unknown usage preserves the checkpoint", c do
    run_local_attempt(c)
    HostedReturn.save(c.root, @notes)
    saved = File.read!(Path.join(c.root, "hosted-return.json"))

    for state <- [:limited, :unknown, :stale] do
      assert_raise RuntimeError, ~r/Hosted Codex unavailable/, fn ->
        HostedReturn.approval(c.root, usage(state))
      end

      refute File.exists?(Path.join(c.root, "hosted-return-decision.json"))
    end

    assert File.read!(Path.join(c.root, "hosted-return.json")) == saved
  end

  test "stale checkpoint and live local writer block return", c do
    run_local_attempt(c)
    HostedReturn.save(c.root, @notes)
    approved = HostedReturn.approval(c.root, usage(:available))
    local_before = File.read!(Path.join(c.root, "local-handoff.json"))
    hosted_before = File.read!(Path.join(c.root, "hosted-return.json"))

    local_path = Path.join(c.root, "local-handoff.json")

    tampered =
      local_path |> File.read!() |> JSON.decode!() |> Map.put("tests", "changed valid notes")

    File.write!(local_path, JSON.encode!(tampered))

    assert_raise RuntimeError, ~r/stale/, fn ->
      HostedReturn.approval(c.root, usage(:available))
    end

    assert_raise RuntimeError, ~r/stale/, fn ->
      HostedReturn.start(c.root, approved, usage(:available))
    end

    File.write!(local_path, local_before)
    assert HostedReturn.approval(c.root, usage(:available)) == approved

    hosted_path = Path.join(c.root, "hosted-return.json")

    tampered_hosted =
      hosted_before |> JSON.decode!() |> Map.put("head", String.duplicate("b", 40))

    File.write!(hosted_path, JSON.encode!(tampered_hosted))

    assert_raise RuntimeError, ~r/stale/, fn ->
      HostedReturn.approval(c.root, usage(:available))
    end

    File.write!(hosted_path, hosted_before)
    assert HostedReturn.approval(c.root, usage(:available)) == approved

    lock = Path.join(git_dir(c.workspace), "local-writer.lock")
    File.mkdir!(lock)

    assert_raise RuntimeError, ~r/Reconcile local writer/, fn ->
      HostedReturn.approval(c.root, usage(:available))
    end

    File.rmdir!(lock)
    assert HostedReturn.approval(c.root, usage(:available)) == approved
  end

  test "interrupted transfer retains intent and requires a fresh attempt", c do
    run_local_attempt(c)
    HostedReturn.save(c.root, @notes)
    approved = HostedReturn.approval(c.root, usage(:available))
    HostedReturn.decide(c.root, approved, "approve", usage(:available))
    hosted_stub(c, 7)

    assert_raise RuntimeError, ~r/retained intent/, fn ->
      HostedReturn.start(c.root, approved, usage(:available))
    end

    assert File.regular?(Path.join(c.root, "hosted-return-intent.json"))
    assert File.regular?(Path.join(c.root, "hosted-return-consumed.json"))
    assert File.regular?(Path.join(c.root, "spent-" <> approved))
    assert File.regular?(Path.join(c.root, "hosted-return.json"))
    args_before = File.read!(Path.join(c.root, "hosted-args"))

    # The hosted launcher retains its fences on failure; reconcile those
    # first, then the retained intent alone still blocks a duplicate start.
    assert File.dir?(Path.join(c.work, ".controller-lock"))

    assert File.dir?(
             Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])
           )

    assert_raise RuntimeError, ~r/Controller lock/, fn ->
      HostedReturn.start(c.root, approved, usage(:available))
    end

    assert File.read!(Path.join(c.root, "hosted-args")) == args_before

    archive = Path.join(c.root, "reconciled-return")
    File.mkdir!(archive)
    File.rename!(Path.join(c.work, ".controller-lock"), Path.join(archive, "controller-lock"))

    File.rename!(
      Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue]),
      Path.join(archive, "claim")
    )

    for file <-
          ~w(hosted-return.json hosted-return-intent.json hosted-return-decision.json hosted-return-consumed.json hosted-return-output.jsonl) do
      File.rename!(Path.join(c.root, file), Path.join(archive, file))
    end

    assert File.read!(Path.join(c.root, "hosted-args")) == args_before
    HostedReturn.save(c.root, @notes)
    fresh = HostedReturn.approval(c.root, usage(:available))
    refute fresh == approved
    HostedReturn.decide(c.root, fresh, "approve", usage(:available))
    hosted_stub(c)
    HostedReturn.start(c.root, fresh, usage(:available))
    assert File.read!(Path.join(c.workspace, "hosted-result")) == "hosted change"
    assert File.read!(Path.join(c.workspace, "local-change.txt")) == "local change"
  end
end
