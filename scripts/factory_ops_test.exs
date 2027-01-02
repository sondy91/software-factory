unless Code.ensure_loaded?(FactoryOps), do: Code.require_file("factory_ops.exs", __DIR__)
System.put_env("FACTORY_QUEUE_TEST", "1")
unless Code.ensure_loaded?(FactoryQueue), do: Code.require_file("factory_queue.exs", __DIR__)
ExUnit.start()

defmodule FactoryOpsTest do
  use ExUnit.Case, async: true

  @id "33333333-3333-3333-3333-333333333333"
  @row %{"id" => @id, "issue" => "AS-990", "reasons" => []}
  @thread "01a2c85c-1210-7fb2-a5fa-08fcf76750a2"

  setup do
    base = Path.join(System.tmp_dir!(), "factory-ops-#{System.unique_integer([:positive])}")
    File.mkdir_p!(base)
    on_exit(fn -> File.rm_rf!(base) end)
    %{base: base, root: Path.join(base, "queue")}
  end

  defp git(dir, args) do
    {out, 0} =
      System.cmd(
        "git",
        ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.invalid" | args],
        stderr_to_stdout: true
      )

    String.trim(out)
  end

  defp repo(dir) do
    File.mkdir_p!(dir)
    git(dir, ["init", "-q"])
    File.write!(Path.join(dir, ".gitignore"), "node_modules/\n")
    git(dir, ["add", "."])
    git(dir, ["commit", "-qm", "chore: base"])
    git(dir, ["rev-parse", "HEAD"])
  end

  defp session(home, events) do
    dir = Path.join(home, "sessions/2026/12/30")
    File.mkdir_p!(dir)
    path = Path.join(dir, "rollout-2026-12-30T13-10-07-#{@thread}.jsonl")

    File.write!(
      path,
      Enum.map_join(events, "\n", &JSON.encode!(%{type: "event_msg", payload: &1})) <> "\n"
    )

    path
  end

  defp limited(reset) do
    [
      %{
        type: "token_count",
        rate_limits: %{primary: %{used_percent: 100, resets_at: reset}, secondary: nil}
      },
      %{
        type: "task_complete",
        completed_at: System.os_time(:second),
        error: %{
          message: "Usage limit. Try again at 3:31 PM.",
          codex_error_info: "usage_limit_exceeded"
        }
      }
    ]
  end

  defp failing_launch(home, events, dirty? \\ false) do
    session(home, events)

    fn %{root: run} ->
      workspace = Path.join([run, "work", "AS-990"])
      base = repo(workspace)
      if dirty?, do: File.write!(Path.join(workspace, "new.txt"), "x\n")

      FactoryOps.write!(Path.join(run, "run.json"), %{
        workspace: workspace,
        base_sha: base,
        codex_home: home
      })

      FactoryOps.write!(Path.join([run, "work", ".factory-outcome.json"]), %{
        outcome: "finished",
        session_id: @thread <> "-" <> @thread
      })

      raise "Missing, unsafe, or oversized record: .factory-worker-report.json"
    end
  end

  test "records the failure reason privately even before a run exists", c do
    {:needs_attention, _, _} =
      FactoryQueue.run_once!(c.root, "/u", fn -> [@row] end, fn _ ->
        raise "Live preflight failed " <> "ghp_" <> "abcdef"
      end)

    path = Path.join([c.root, "dispatches", @id, "failure.json"])
    assert Bitwise.band(File.stat!(path).mode, 0o777) == 0o600

    assert [%{"failure" => %{"message" => "Live preflight failed [redacted]"}}] =
             FactoryQueue.dispatches(c.root)
  end

  test "parses Codex reset times", _ do
    now = 1_798_657_808
    local = fn at -> :calendar.system_time_to_local_time(at, :second) end

    assert local.(FactoryOps.parse_reset("try again at Jan 6th, 2027 3:58 PM.", now)) ==
             {{2027, 1, 6}, {15, 59, 0}}

    at = FactoryOps.parse_reset("or try again at 12:05 AM.", now)
    assert {_, {0, 6, 0}} = local.(at)
    assert at > now and at <= now + 86_460
    assert FactoryOps.parse_reset("unknown", now) == now + 3600
  end

  test "a usage limit on an untouched workspace defers dispatch and frees the queue", c do
    reset = System.os_time(:second) + 7200
    owner = self()

    hooks = %{
      notify: fn title, _ -> send(owner, {:notify, title}) end,
      requeue: fn id, issue -> send(owner, {:requeue, id, issue}) end
    }

    assert {:deferred, "AS-990", run} =
             FactoryQueue.run_once!(
               c.root,
               "/u",
               fn -> [@row] end,
               failing_launch(Path.join(c.base, "codex"), limited(reset)),
               hooks
             )

    assert_received {:requeue, @id, "AS-990"}
    assert_received {:notify, "Hosted Codex deferred"}
    assert FactoryOps.read(Path.join(run, "failure.json"))["code"] == "usage_limit_exceeded"
    assert FactoryQueue.deferral(c.root)["until"] == reset
    assert is_nil(FactoryQueue.deferral(c.root, reset + 1))

    assert %{candidate: nil, busy: false, skipped: [%{reasons: [reason]}]} =
             FactoryQueue.preview(c.root, [@row])

    assert reason =~ "deferred"
    File.rm!(Path.join(c.root, "deferral.json"))
    assert %{candidate: @row} = FactoryQueue.preview(c.root, [@row])
  end

  test "other Codex failures and touched workspaces still hold", c do
    reset = System.os_time(:second) + 7200

    assert {:needs_attention, _, run} =
             FactoryQueue.run_once!(
               c.root,
               "/u",
               fn -> [@row] end,
               failing_launch(Path.join(c.base, "codex"), limited(reset), true)
             )

    assert FactoryOps.read(Path.join(run, "failure.json"))["untouched"] == false
    assert is_nil(FactoryQueue.deferral(c.root))

    other = Path.join(c.base, "other")
    events = [%{type: "task_complete", error: %{message: "boom", codex_error_info: "other"}}]

    assert {:needs_attention, _, run} =
             FactoryQueue.run_once!(
               other,
               "/u",
               fn -> [@row] end,
               failing_launch(Path.join(c.base, "codex2"), events)
             )

    assert FactoryOps.read(Path.join(run, "failure.json"))["message"] == "boom"
  end

  test "release and retry check processes and claims first", c do
    idle = fn _, _ -> [] end
    assert_raise RuntimeError, ~r/not held/, fn -> FactoryQueue.release!(c.root) end

    {:needs_attention, _, run} =
      FactoryQueue.run_once!(c.root, "/u", fn -> [@row] end, fn _ -> raise "x" end)

    assert_raise RuntimeError, ~r/held/, fn -> FactoryQueue.retry!(c.root, "AS-990") end

    assert_raise RuntimeError, ~r/still active/, fn ->
      FactoryQueue.release!(c.root, inspect: fn _, _ -> ["PID 1"] end)
    end

    assert Enum.any?(
             FactoryQueue.busy_processes(run, System.pid()),
             &String.starts_with?(&1, "runner PID ")
           )

    claim = Path.join([c.base, "claims", @id])
    File.mkdir_p!(claim)
    assert_raise RuntimeError, ~r/claim/, fn -> FactoryQueue.release!(c.root, inspect: idle) end

    assert {"AS-990", archive} = FactoryQueue.release!(c.root, inspect: idle, stale_claim: true)
    assert archive == Path.join([c.base, "queue-reconciled", Path.basename(run)])
    refute File.exists?(claim)

    assert_raise RuntimeError, ~r/published/, fn ->
      FactoryQueue.retry!(c.root, "AS-990", inspect: idle, published: fn _ -> true end)
    end

    assert_raise RuntimeError, ~r/no previous/, fn -> FactoryQueue.retry!(c.root, "AS-1") end

    FactoryQueue.retry!(c.root, "AS-990",
      inspect: idle,
      published: fn _ -> false end,
      requeue: fn @id, "AS-990" -> :ok end
    )

    assert %{candidate: @row} = FactoryQueue.preview(c.root, [@row])
  end

  test "failed process-table inspection holds the run instead of crashing or releasing it", c do
    bin = Path.join(c.base, "bin")
    File.mkdir!(bin)
    ps = Path.join(bin, "ps")
    File.write!(ps, "#!/bin/sh\nexit 1\n")
    File.chmod!(ps, 0o700)

    script = """
    System.put_env("FACTORY_QUEUE_TEST", "1")
    Code.require_file(#{inspect(Path.join(__DIR__, "factory_queue.exs"))})
    IO.inspect(FactoryQueue.busy_processes("/nonexistent/run", nil))
    """

    {output, status} =
      System.cmd(System.find_executable("elixir"), ["-e", script],
        env: [{"PATH", bin <> ":" <> System.fetch_env!("PATH")}],
        stderr_to_stdout: true
      )

    assert status == 0
    assert output =~ ~s(["process inspection failed"])
  end

  test "dependencies are cached once, staged, and removed", c do
    source = Path.join(c.base, "source")
    repo(source)
    cache = Path.join(c.base, "cache")
    assert is_nil(FactoryOps.deps_cache(source, cache, fn _ -> flunk("no lockfile") end))
    File.write!(Path.join(source, "package.json"), "{}")
    File.write!(Path.join(source, "package-lock.json"), "{}")
    assert is_nil(FactoryOps.deps_cache(source, cache, fn _ -> 1 end))

    modules =
      FactoryOps.deps_cache(source, cache, fn dir ->
        File.mkdir!(Path.join(dir, "node_modules"))
        File.write!(Path.join(dir, "node_modules/tool"), "x")
        0
      end)

    assert FactoryOps.deps_cache(source, cache, fn _ -> flunk("reinstalled") end) == modules
    staged = Path.join(source, "node_modules/tool")

    assert_raise RuntimeError, fn ->
      FactoryOps.with_deps(modules, source, fn ->
        assert File.exists?(staged)
        raise "qa failed"
      end)
    end

    refute File.exists?(staged)
    assert File.exists?(Path.join(modules, "tool"))
  end

  test "awake returns the wrapped result" do
    assert FactoryOps.awake(fn -> :done end) == :done
  end
end
