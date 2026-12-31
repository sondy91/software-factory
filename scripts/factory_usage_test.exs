System.put_env("FACTORY_CLI_TEST", "1")
unless Code.ensure_loaded?(FactoryCLI), do: Code.require_file("factory_cli.exs", __DIR__)
ExUnit.start()

defmodule FactoryUsageTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  @id "99999999-9999-9999-9999-999999999999"
  @row %{"id" => @id, "issue" => "AS-980", "reasons" => [], "labels" => ["factory-run"]}
  @thread "01a2c85c-1210-7fb2-a5fa-08fcf76750a2"

  setup do
    base = Path.join(System.tmp_dir!(), "factory-usage-#{System.unique_integer([:positive])}")
    queue = Path.join(base, "queue")
    File.mkdir_p!(queue)
    on_exit(fn -> File.rm_rf!(base) end)
    path = Path.join(base, "models.json")

    FactoryOps.write!(path, %{
      models: %{"model-muse" => "muse:30b", "model-qwen" => "qwen:35b"},
      fallback: "model-muse"
    })

    %{
      base: base,
      queue: queue,
      path: path,
      reset: System.os_time(:second) + 7200,
      opts: [path: path, get: &ollama/2, state: base, simulate: nil]
    }
  end

  defp ollama("/api/tags", _),
    do: %{
      "models" => [
        %{"name" => "muse:30b", "digest" => "d1"},
        %{"name" => "qwen:35b", "digest" => "d2"}
      ]
    }

  defp ollama(_, _), do: %{}

  defp reading(used, reset),
    do: %{
      "windows" => [
        %{"used" => 10, "resets_at" => reset + 9},
        %{"used" => used, "resets_at" => reset}
      ]
    }

  defp usage(c, used), do: [read: fn "codex" -> reading(used, c.reset) end] ++ c.opts
  defp route(c, opts, row \\ @row), do: hd(FactoryQueue.route(c.queue, [row], opts))

  defp qualify(c, name),
    do: FactoryModels.trial!([name: name, run: fn _, _ -> %{"passed" => true} end] ++ c.opts)

  test "work moves at the cutoff in any window", c do
    assert route(c, usage(c, 89)) == @row

    for used <- [90, 100] do
      File.rm(Path.join(c.queue, "deferral.json"))
      row = route(c, usage(c, used))
      assert row["local"]["model"] == "muse:30b"
      assert %{"from" => "codex", "label" => "hosted", "until" => until} = row["fallback"]
      assert until == c.reset
      assert row["fallback"]["reason"] =~ "#{used}% used"
      assert FactoryQueue.preview(c.queue, [row]).candidate == row
    end

    # The stored deferral answers until the reset, then the cloud is back.
    assert route(c, [read: fn _ -> flunk("read again") end] ++ c.opts)["fallback"]
    later = [now: c.reset + 1, read: fn _ -> reading(0, c.reset + 9000) end] ++ c.opts
    assert route(c, later) == @row
  end

  test "a distant reset is reported in full and rechecked daily", c do
    now = System.os_time(:second)
    reset = now + 3 * 86_400
    opts = [now: now, read: fn _ -> reading(95, reset) end]
    assert FactoryUsage.check(c.queue, "grok", opts)["until"] == reset
    assert FactoryUsage.deferral(c.queue, "grok", now)["until"] == now + 86_400

    stored = FactoryUsage.check(c.queue, "grok", now: now, read: fn _ -> flunk("read again") end)
    assert stored["until"] == reset
    assert stored["reason"] =~ FactoryUsage.local_time(reset)

    later = [now: now + 86_401, read: fn _ -> reading(0, reset) end]
    assert FactoryUsage.available?(FactoryUsage.check(c.queue, "grok", later))
  end

  test "display shows usage left, also while deferred", c do
    show = &FactoryUsage.describe(FactoryUsage.observe(c.queue, "codex", &1))
    assert show.(usage(c, 40)) == "60% left, switches at 10% left"

    timed = %{
      "windows" => [
        %{"used" => 100, "resets_at" => c.reset, "minutes" => 300},
        %{"used" => 61, "resets_at" => c.reset + 9, "minutes" => 10_080}
      ]
    }

    until = FactoryUsage.local_time(c.reset)
    expected = "5h 0% left, weekly 39% left, out of usage until #{until}."
    assert show.([read: fn _ -> timed end] ++ c.opts) == expected
    assert show.([read: fn _ -> timed end] ++ c.opts) == expected
    assert show.([read: fn _ -> %{"error" => "x"} end] ++ c.opts) =~ "0% left, out of usage"
    assert show.([read: fn _ -> reading(0, c.reset) end] ++ c.opts) =~ "out of usage"
  end

  test "doctor warns about usage and passes an active run", c do
    ctx = %{queue: c.queue, service: c.base, config: %{}, models: usage(c, 95)}
    check = FactoryCLI.usage_check(ctx, "codex")

    assert capture_io(fn -> assert FactoryCLI.report([check]) == :ok end) =~
             "WARN  Hosted Codex usage: 5% left, out of usage until"

    capture_io(fn ->
      assert_raise RuntimeError, ~r/1 check/, fn ->
        FactoryCLI.report([check, {"x", fn -> false end}])
      end
    end)

    # Looking at usage without a fallback starts no deferral.
    File.rm!(Path.join(c.queue, "deferral.json"))
    FactoryOps.write!(c.path, %{models: %{}})
    assert {_, warn} = FactoryCLI.usage_check(ctx, "codex")
    assert warn.() == :warn and is_nil(FactoryQueue.deferral(c.queue))

    launch = fn _ ->
      assert {"Queue is running AS-980", ok} = FactoryCLI.queue_check(ctx)
      assert ok.()
      raise "stop"
    end

    FactoryQueue.run_once!(c.queue, "/u", fn -> [@row] end, launch)
    assert {"Queue is clear", clear} = FactoryCLI.queue_check(ctx)
    refute clear.()
  end

  test "cutoffs are configurable and validated", c do
    config = %{models: %{"model-muse" => "muse:30b"}, fallback: "model-muse"}
    FactoryOps.write!(c.path, Map.put(config, :cutoffs, %{codex: 50}))
    assert route(c, usage(c, 60))["fallback"]

    for bad <- [%{fallback: "model-x"}, %{cutoffs: %{codex: 0}}, %{cutoffs: %{other: 50}}] do
      FactoryOps.write!(c.path, Map.merge(config, bad))
      assert_raise RuntimeError, fn -> FactoryModels.load!(c.path) end
      assert [_] = route(c, usage(c, 10))["reasons"]
    end
  end

  test "unknown or stale usage moves only this attempt", c do
    for value <- [%{"error" => "offline"}, %{}, %{"windows" => []}, reading(5, 1000), nil] do
      row = route(c, [read: fn _ -> value end] ++ c.opts)
      assert row["fallback"]["reason"] =~ "usage is unknown"
      assert is_nil(FactoryQueue.deferral(c.queue))
    end

    assert route(c, [read: fn _ -> raise "x" end] ++ c.opts)["fallback"]
    assert route(c, usage(c, 5)) == @row

    blocked = Map.put(reading(50, c.reset), "exhausted", true)
    assert FactoryUsage.judge("codex", blocked, 90, 0)["until"] == c.reset
  end

  test "simulation only removes a harness and is not stored", c do
    opts = Keyword.put(usage(c, 5), :simulate, "codex")
    assert route(c, opts)["fallback"]["reason"] =~ "simulated"
    assert is_nil(FactoryQueue.deferral(c.queue))
    assert FactoryUsage.available?(FactoryUsage.check(c.queue, "codex", [fresh: true] ++ opts))
    assert route(c, Keyword.put(usage(c, 95), :simulate, "other"))["fallback"]
  end

  test "local labels, waiting, and installs without a fallback", c do
    [local] = FactoryModels.annotate([%{@row | "labels" => ["model-qwen"]}], c.opts)
    assert route(c, [read: fn _ -> flunk("no check") end] ++ c.opts, local) == local

    down = Keyword.put(usage(c, 95), :get, fn _, _ -> nil end)
    assert [reason] = route(c, down)["reasons"]
    assert reason =~ "out of usage" and reason =~ "Ollama is not running"
    assert route(c, usage(c, 95))["local"]["model"] == "muse:30b"

    FactoryOps.write!(c.path, %{models: %{"model-muse" => "muse:30b"}})
    assert route(c, [read: fn _ -> flunk("no check") end] ++ c.opts) == @row
  end

  test "a fallback run binds the original label and records why", c do
    row = route(c, usage(c, 95))
    run = Path.join(c.base, "run")
    File.mkdir!(run)

    launch = fn opts ->
      assert opts.timeout == 3600
      {state, env} = FactoryRun.model_setup!(run, opts)
      assert state["fallback"]["from"] == "codex" and state["model_label"] == "model-muse"
      assert {~c"FACTORY_MODEL_LABEL", ~c"hosted"} in env
      File.mkdir!(opts.root)
      FactoryOps.write!(Path.join(opts.root, "run.json"), state)
    end

    assert {:ready_for_review, _, _} =
             FactoryQueue.run_once!(c.queue, "/u", fn -> [row] end, launch)

    ctx = %{queue: c.queue, service: c.base, config: %{}, models: usage(c, 95)}
    assert capture_io(fn -> FactoryCLI.main(["show", "AS-980"], ctx) end) =~ "95% used"

    assert capture_io(fn -> FactoryCLI.main(["status"], ctx) end) =~
             "muse:30b covers Hosted Codex"

    assert capture_io(fn -> FactoryCLI.main(["models"], ctx) end) =~ "Fallback: muse:30b"
  end

  defp cut_off(c, code \\ "usage_limit_exceeded", extra \\ fn _ -> :ok end) do
    home = Path.join(c.base, "codex#{System.unique_integer([:positive])}")
    dir = Path.join(home, "sessions/2026/12/30")
    File.mkdir_p!(dir)

    events = [
      %{type: "token_count", rate_limits: %{primary: %{used_percent: 100, resets_at: c.reset}}},
      %{type: "task_complete", error: %{message: "Usage limit.", codex_error_info: code}}
    ]

    File.write!(
      Path.join(dir, "rollout-x-#{@thread}.jsonl"),
      Enum.map_join(events, "\n", &JSON.encode!(%{type: "event_msg", payload: &1}))
    )

    fn %{root: run} ->
      work = Path.join(run, "work")
      File.mkdir_p!(work)
      File.write!(Path.join(work, "partial.txt"), "half done")
      FactoryOps.write!(Path.join(run, "run.json"), %{codex_home: home})

      FactoryOps.write!(Path.join(work, ".factory-outcome.json"), %{
        outcome: "finished",
        session_id: @thread
      })

      extra.(run)
      raise "no report"
    end
  end

  defp hooks(extra \\ %{}),
    do:
      Map.merge(
        %{fallback: true, inspect: fn _, _ -> [] end, published: fn _ -> false end},
        extra
      )

  test "an interrupted run is kept and its retry stays local", c do
    assert {:deferred, _, run} =
             FactoryQueue.run_once!(c.queue, "/u", fn -> [@row] end, cut_off(c), hooks())

    assert File.read!(Path.join(run, "work/partial.txt")) == "half done"
    File.rm!(Path.join(c.queue, "deferral.json"))

    assert [_] = route(c, Keyword.put(usage(c, 0), :get, fn _, _ -> nil end))["reasons"]
    row = route(c, usage(c, 0))
    assert row["fallback"]["previous_run"] == run

    # A failed fallback run holds the queue.
    assert {:needs_attention, _, _} =
             FactoryQueue.run_once!(c.queue, "/u", fn -> [row] end, cut_off(c), hooks())

    assert is_nil(FactoryQueue.handoff(c.queue, @id))
  end

  test "uncertain interruptions hold the queue", c do
    cases = [
      {cut_off(c, "other"), hooks()},
      {cut_off(c), hooks(%{inspect: fn _, _ -> ["PID 1"] end})},
      {cut_off(c), hooks(%{published: fn _ -> true end})},
      {cut_off(c), hooks(%{published: fn _ -> raise "offline" end})},
      {cut_off(c, "usage_limit_exceeded", &File.mkdir!(Path.join(&1, "work/.controller-lock"))),
       hooks()},
      {cut_off(c, "usage_limit_exceeded", &File.write!(Path.join(&1, "commit.json"), "{}")),
       hooks()}
    ]

    for {{launch, hooks}, i} <- Enum.with_index(cases) do
      queue = Path.join(c.base, "q#{i}")

      assert {:needs_attention, _, _} =
               FactoryQueue.run_once!(queue, "/u", fn -> [@row] end, launch, hooks)

      assert is_nil(FactoryQueue.handoff(queue, @id))
      assert is_nil(FactoryQueue.deferral(queue))
    end
  end

  test "each reviewer keeps its own trial", c do
    FactoryOps.write!(Path.join(c.base, "reviewer-trial.json"), %{model: "muse:30b", digest: "d1"})

    assert FactoryModels.qualified("muse:30b", c.opts) == {:local, "muse:30b"}
    qualify(c, "model-qwen")
    assert FactoryModels.qualified("qwen:35b", c.opts) == {:local, "qwen:35b"}
    assert FactoryModels.qualified("muse:30b", c.opts) == {:local, "muse:30b"}

    ctx = %{
      queue: c.queue,
      service: c.base,
      config: %{},
      models: [run: fn _, _ -> %{"passed" => true} end] ++ c.opts
    }

    assert capture_io(fn -> FactoryCLI.main(["models", "trial"], ctx) end) =~ "muse:30b passed"
    refute File.exists?(Path.join(c.base, "reviewer-trial.json"))
    assert FactoryModels.qualified("muse:30b", c.opts) == {:local, "muse:30b"}
  end

  test "reviews follow the same rule", c do
    run = Path.join(c.base, "run")
    File.mkdir!(run)
    choose = &FactoryDeliver.choose(c.queue, run, usage(c, &1))
    assert %{reviewer: :hosted, spare: "muse:30b", move: nil} = choose.(10)
    assert %{reviewer: {:wait, why}} = choose.(95)
    assert why =~ "out of usage" and why =~ "factory models trial"
    qualify(c, "model-muse")
    assert %{reviewer: {:local, "muse:30b"}, move: %{"from" => "codex"}} = choose.(95)

    loop = fn [_, mode, ^run, "a1"], env -> {mode, Map.new(env)} end
    settle = &FactoryDeliver.settle(c.queue, run, "a1", "muse:30b", [loop: loop] ++ usage(c, &1))
    assert {"abandon", _} = settle.(20)
    assert {"handoff", %{"FACTORY_REVIEWER_MODEL" => "muse:30b"} = env} = settle.(100)
    assert JSON.decode!(env["FACTORY_REVIEW_FALLBACK"])["from"] == "codex"

    File.rm!(Path.join(c.queue, "deferral.json"))

    FactoryOps.write!(Path.join(run, "independent-review.json"), %{
      rounds: [],
      handoffs: [%{to: "muse:30b"}]
    })

    assert %{reviewer: {:local, "muse:30b"}, resume: true} = choose.(0)
  end

  test "delivery reviews once more after a handoff", c do
    run = Path.join(c.base, "run")
    File.mkdir!(run)
    d = %{"issue" => "AS-980", "step" => "review"}
    ops = %{review_wait: fn ^run -> false end, notify: fn _, _ -> :ok end}
    handoff = Map.put(ops, :review, fn _ -> %{"decision" => "handoff", "reviewer" => "m"} end)

    assert %{"step" => "review", "handoff" => "m"} =
             next = FactoryDeliver.advance(run, d, handoff)

    refute next["inflight"]
    assert %{"step" => "parked"} = FactoryDeliver.advance(run, next, handoff)

    pass = Map.put(ops, :review, fn _ -> %{"decision" => "pass", "approval" => "ok"} end)
    assert %{"step" => "post"} = FactoryDeliver.advance(run, next, pass)
  end
end
