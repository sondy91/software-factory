System.put_env("FACTORY_CLI_TEST", "1")
unless Code.ensure_loaded?(FactoryCLI), do: Code.require_file("factory_cli.exs", __DIR__)
ExUnit.start()

defmodule FactoryGrokTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  @id "66666666-6666-6666-6666-666666666666"
  @session "01a2c85c-1210-7fb2-a5fa-08fcf76750a2-01a2c85c-1210-7fb2-a5fa-08fcf76750a3"
  @config %{
    models: %{"model-muse" => "muse:30b"},
    fallback: "model-muse",
    default: "grok",
    reviewer: "grok",
    grok: %{timeout: 600}
  }

  setup do
    base = Path.join(System.tmp_dir!(), "factory-grok-#{System.unique_integer([:positive])}")
    queue = Path.join(base, "queue")
    File.mkdir_p!(queue)
    on_exit(fn -> File.rm_rf!(base) end)
    path = Path.join(base, "models.json")
    FactoryOps.write!(path, @config)

    %{
      base: base,
      queue: queue,
      path: path,
      reset: System.os_time(:second) + 7200,
      opts: [path: path, get: &ollama/2, state: base, simulate: nil, grok_login: fn -> nil end]
    }
  end

  defp ollama("/api/tags", _), do: %{"models" => [%{"name" => "muse:30b", "digest" => "d1"}]}
  defp ollama(_, _), do: %{}

  defp reading(c, used), do: %{"windows" => [%{"used" => used, "resets_at" => c.reset}]}

  defp usage(c, grok, codex \\ 10) do
    [read: fn h -> reading(c, if(h == "grok", do: grok, else: codex)) end] ++ c.opts
  end

  defp row(labels),
    do: %{"id" => @id, "issue" => "AS-970", "reasons" => [], "labels" => ["factory-run" | labels]}

  defp pick(c, labels \\ []), do: hd(FactoryModels.annotate([row(labels)], c.opts))
  defp route(c, opts, labels \\ []), do: hd(FactoryQueue.route(c.queue, [pick(c, labels)], opts))
  defp ctx(c, opts), do: %{queue: c.queue, service: c.base, config: %{}, models: opts}
  defp cli(c, opts, args), do: capture_io(fn -> FactoryCLI.main(args, ctx(c, opts)) end)

  defp qualify(c, name),
    do:
      FactoryModels.trial!([name: name, run: fn _, _ -> %{"passed" => true} end] ++ usage(c, 10))

  test "configuration and labels select the harness", c do
    assert %{"harness" => "grok", "cloud" => cloud} = pick(c)
    assert %{"label" => "hosted", "model" => "grok-4.7", "cutoff" => 80} = cloud
    assert pick(c, ["model-grok"])["cloud"]["label"] == "model-grok"
    assert pick(c, ["model-codex"])["harness"] == "codex"
    assert pick(c, ["model-muse"])["local"]["model"] == "muse:30b"
    assert [reason] = pick(c, ["model-grok", "model-muse"])["reasons"]
    assert reason =~ "Conflicting"

    FactoryOps.write!(c.path, %{grok: %{}})
    assert pick(c)["cloud"] == %{"harness" => "codex", "label" => "hosted", "effort" => "low"}
    assert pick(c, ["model-grok"])["harness"] == "grok"

    FactoryOps.write!(c.path, %{models: %{}})
    assert pick(c)["cloud"] == %{"harness" => "codex", "label" => "hosted", "effort" => "low"}
    assert [reason] = pick(c, ["model-grok"])["reasons"]
    assert reason =~ "Grok is not set up"
    assert FactoryModels.harnesses(FactoryModels.load!(c.path)) == ["codex"]

    for bad <- [
          %{default: "other"},
          %{models: %{"model-grok" => "x"}},
          %{models: %{"model-codex" => "x"}},
          %{grok: "x"},
          %{grok: %{model: "gpt-9"}},
          %{grok: %{timeout: 5}},
          %{grok: %{api: true}}
        ] do
      FactoryOps.write!(c.path, bad)
      assert_raise RuntimeError, fn -> FactoryModels.load!(c.path) end
    end
  end

  test "Grok work moves to the fallback at 80 percent", c do
    assert is_nil(route(c, usage(c, 79))["fallback"])

    for {labels, bound} <- [{[], "hosted"}, {["model-grok"], "model-grok"}] do
      moved = route(c, usage(c, 80), labels)
      assert moved["local"]["model"] == "muse:30b"
      refute moved["cloud"]
      assert %{"from" => "grok", "label" => ^bound} = moved["fallback"]
    end

    # Each harness has its own deferral.
    assert FactoryUsage.deferral(c.queue, "grok")
    assert is_nil(FactoryQueue.deferral(c.queue))
    assert is_nil(route(c, usage(c, 80), ["model-codex"])["fallback"])
    assert [%{reasons: [why]}] = FactoryQueue.preview(c.queue, [pick(c)]).skipped
    assert why =~ "Grok is deferred"

    File.rm!(FactoryUsage.deferral_path(c.queue, "grok"))
    assert route(c, [read: fn _ -> %{"error" => "x"} end] ++ c.opts)["fallback"]
    paid = Map.merge(reading(c, 5), %{"exhausted" => true, "why" => "pay-as-you-go spend"})
    assert route(c, [read: fn _ -> paid end] ++ c.opts)["fallback"]["reason"] =~ "pay-as-you-go"
  end

  test "without a fallback Grok waits for usage", c do
    FactoryOps.write!(c.path, %{default: "grok", cutoffs: %{grok: 50}})
    assert route(c, usage(c, 40))["cloud"]["cutoff"] == 50
    assert [why] = route(c, [read: fn _ -> %{} end] ++ c.opts)["reasons"]
    assert why =~ "Grok usage is unknown"
    assert [why] = route(c, usage(c, 60))["reasons"]
    assert why =~ "Grok is out of usage"
    FactoryOps.write!(c.path, %{reviewer: "grok"})
    assert %{reviewer: {:wait, why}} = FactoryDeliver.choose(c.queue, nil, usage(c, 60))
    assert why =~ "Grok is out of usage"
  end

  test "a Grok run records its harness and binds its label", c do
    chosen = route(c, usage(c, 10), ["model-grok"])

    launch = fn opts ->
      assert opts.timeout == 600
      File.mkdir_p!(opts.root)
      {state, env} = FactoryRun.model_setup!(opts.root, opts)
      assert state == %{"harness" => "grok", "model" => "grok-4.7", "effort" => "low"}
      assert {~c"FACTORY_EVAL_GROK", ~c"1"} in env
      assert {~c"FACTORY_MODEL_LABEL", ~c"model-grok"} in env
      settings = FactoryOps.read(Path.join(opts.root, "grok-settings.json"))
      assert settings["cutoff"] == 80 and settings["max_turns"] == 100
      assert settings["effort"] == "low"
      assert settings["deadline"] < System.os_time(:second) + 600
      FactoryOps.write!(Path.join(opts.root, "run.json"), state)

      event = %{
        type: "assistant",
        message: %{
          content: [
            %{type: "tool_use", name: "run_terminal_command", input: %{command: "npm test"}},
            %{type: "text", text: "All done"}
          ]
        }
      }

      File.write!(Path.join(opts.root, "grok-events.jsonl"), JSON.encode!(event) <> "\n")
    end

    FactoryQueue.run_once!(c.queue, "/u", fn -> [chosen] end, launch)
    opts = usage(c, 10)
    assert cli(c, opts, ["show", "AS-970"]) =~ "Harness    Grok"
    assert cli(c, opts, ["logs", "AS-970"]) =~ "$ npm test\nAll done"

    assert_raise RuntimeError, ~r/only Codex/, fn ->
      WorkerContinuation.binding!(c.base, %{}, %{"harness" => "grok"})
    end
  end

  test "the CLI shows the harness, login, and usage", c do
    status = cli(c, usage(c, 42), ["status"])
    assert status =~ "Default    Grok (grok-4.7)"
    assert status =~ "Grok subscription signed in"
    assert status =~ "58% left, switches at 20% left"
    assert status =~ "factory models trial grok"

    models = cli(c, usage(c, 85), ["models"])
    assert models =~ "No model label: Grok (grok-4.7)"
    assert models =~ "model-codex: hosted Codex"
    assert models =~ "muse:30b covers Grok"

    out = Keyword.put(usage(c, 10), :grok_login, fn -> "Grok is not signed in" end)
    assert cli(c, out, ["status"]) =~ "Grok is not signed in"
  end

  defp dead_pid do
    {pid, 0} = System.cmd("sh", ["-c", "echo $$"])
    String.trim(pid)
  end

  defp cut_off(c, change \\ %{}) do
    fn %{root: run} = opts ->
      work = Path.join(run, "work")
      File.mkdir_p!(work)
      {state, _} = FactoryRun.model_setup!(run, opts)
      FactoryOps.write!(Path.join(run, "run.json"), state)

      FactoryOps.write!(
        Path.join(work, ".factory-outcome.json"),
        Map.merge(
          %{"issue_id" => @id, "outcome" => "failed", "session_id" => @session},
          change[:outcome] || %{}
        )
      )

      FactoryOps.write!(
        Path.join(run, "grok-result.json"),
        Map.merge(
          %{
            "session_id" => @session,
            "status" => "failed",
            "code" => "usage_limit_exceeded",
            "message" => "Grok reached its usage limit.",
            "resets_at" => c.reset,
            "processes_ended" => true
          },
          change[:result] || %{}
        )
      )

      unless change[:no_claim] do
        claim = Path.join([c.base, "claims", @id])
        File.mkdir_p!(claim)
        File.write!(Path.join(claim, "work-root"), (change[:claim] || work) <> "\n")
        File.write!(Path.join(claim, "launcher-pid"), (change[:pid] || dead_pid()) <> "\n")
      end

      raise "Controller exited with status 1"
    end
  end

  defp dispatch(c, queue, launch, hooks \\ %{}) do
    hooks =
      Map.merge(
        %{fallback: true, inspect: fn _, _ -> [] end, published: fn _ -> false end},
        hooks
      )

    FactoryQueue.run_once!(queue, "/u", fn -> [pick(c)] end, launch, hooks)
  end

  test "an interrupted Grok run archives its claim and moves to the fallback", c do
    assert {:deferred, _, run} = dispatch(c, c.queue, cut_off(c))
    refute File.exists?(Path.join([c.base, "claims", @id]))
    assert [archived] = Path.wildcard(Path.join(c.base, "claims/archive/*/claim/work-root"))
    assert File.read!(archived) =~ run
    assert FactoryUsage.deferral(c.queue, "grok")
    assert is_nil(FactoryQueue.deferral(c.queue))
    assert FactoryQueue.handoff(c.queue, @id)["from"] == "grok"

    File.rm!(FactoryUsage.deferral_path(c.queue, "grok"))
    assert route(c, usage(c, 0))["fallback"]["previous_run"] == run
  end

  test "without a fallback an interrupted Grok run waits for the reset", c do
    assert {:deferred, _, _} = dispatch(c, c.queue, cut_off(c), %{fallback: false})
    refute File.exists?(Path.join([c.base, "claims", @id]))
    assert FactoryUsage.deferral(c.queue, "grok")
    assert is_nil(FactoryQueue.handoff(c.queue, @id))
  end

  test "uncertain Grok interruptions hold the queue and keep the claim", c do
    cases = [
      {%{result: %{"code" => "grok_error"}}, %{}},
      {%{result: %{"processes_ended" => false}}, %{}},
      {%{result: %{"status" => "running"}}, %{}},
      {%{result: %{"session_id" => "other"}}, %{}},
      {%{outcome: %{"session_id" => "unavailable"}}, %{}},
      {%{outcome: %{"outcome" => "finished"}}, %{}},
      {%{claim: "/elsewhere/work"}, %{}},
      {%{pid: System.pid()}, %{}},
      {%{}, %{inspect: fn _, _ -> ["PID 1"] end}},
      {%{}, %{published: fn _ -> true end}}
    ]

    claim = Path.join([c.base, "claims", @id])

    for {{change, hooks}, i} <- Enum.with_index(cases) do
      queue = Path.join(c.base, "q#{i}")
      assert {:needs_attention, _, _} = dispatch(c, queue, cut_off(c, change), hooks)
      assert File.dir?(claim)
      assert is_nil(FactoryQueue.handoff(queue, @id))
      File.rm_rf!(claim)
    end

    assert {:needs_attention, _, _} =
             dispatch(c, c.queue, cut_off(c, %{no_claim: true}))
  end

  test "delivery requires a confirmed Grok result", c do
    run = Path.join(c.base, "run")
    work = Path.join(run, "work")
    workspace = Path.join(work, "AS-970")
    File.mkdir_p!(workspace)
    outcome = %{"issue_id" => @id, "outcome" => "finished", "session_id" => @session}
    FactoryOps.write!(Path.join(work, ".factory-outcome.json"), outcome)

    FactoryOps.write!(Path.join(run, "run.json"), %{
      issue_id: @id,
      issue_key: "AS-970",
      issue_url: "https://linear.app/austins-personal-workspace/issue/AS-970",
      repo: "o/r",
      base: "main",
      base_sha: String.duplicate("a", 40),
      scratch: Path.join(run, "scratch"),
      work: work,
      workspace: workspace,
      harness: "grok",
      model: "grok-4.7"
    })

    report = Path.join(workspace, ".factory-worker-report.json")

    FactoryOps.write!(report, %{
      issue: "AS-970",
      status: "ready",
      summary: "Done",
      tests: "Passed",
      improvement: "none"
    })

    result = %{"session_id" => @session, "status" => "finished", "processes_ended" => true}
    save = &FactoryOps.write!(Path.join(run, "grok-result.json"), Map.merge(result, &1))
    assert_raise RuntimeError, ~r/did not confirm/, fn -> FactoryRun.validate_run!(run) end
    save.(%{"processes_ended" => false})
    assert_raise RuntimeError, ~r/did not confirm/, fn -> FactoryRun.review!(run) end
    save.(%{"status" => "failed", "code" => "grok_leak"})
    assert_raise RuntimeError, ~r/exposed/, fn -> FactoryRun.review!(run) end
    refute File.exists?(Path.join(run, "report.json"))
    save.(%{})
    assert {_, %{"summary" => "Done"}} = FactoryRun.validate_run!(run)

    home = Path.join(c.base, "home")
    File.mkdir_p!(Path.join(home, ".software-factory/grok"))
    value = String.duplicate("k9", 30)
    FactoryOps.write!(Path.join(home, ".software-factory/grok/auth.json"), %{a: %{key: value}})
    assert :ok = FactoryOps.grok_screen!([report], [{"HOME", home}])
    File.write!(report, "x" <> value)

    assert_raise RuntimeError, ~r/Grok credential/, fn ->
      FactoryOps.grok_screen!([report], [{"HOME", home}])
    end
  end

  test "the Grok reviewer is qualified separately and falls back", c do
    run = Path.join(c.base, "run")
    File.mkdir!(run)
    choose = &FactoryDeliver.choose(c.queue, run, usage(c, &1))
    assert %{reviewer: {:wait, why}} = choose.(10)
    assert why =~ "factory models trial grok"

    qualify(c, "model-muse")
    assert %{reviewer: {:local, "muse:30b"}, move: %{"from" => "grok"}} = choose.(90)
    File.rm!(FactoryUsage.deferral_path(c.queue, "grok"))

    assert_raise RuntimeError, ~r/simulated/, fn ->
      FactoryModels.trial!(Keyword.put(usage(c, 10), :simulate, "grok"))
    end

    passing = fn "grok-4.7", env ->
      assert {"FACTORY_REVIEW_HARNESS", "grok"} in env
      %{"passed" => true}
    end

    assert cli(c, [run: passing] ++ usage(c, 10), ["models", "trial"]) =~ "grok-4.7 passed"
    assert %{reviewer: {:grok, "grok-4.7"}, spare: "muse:30b", harness: "grok"} = choose.(10)
    assert FactoryModels.qualified("muse:30b", c.opts) == {:local, "muse:30b"}
    refute FactoryDeliver.review_wait?(c.queue, {:grok, "grok-4.7"})
    assert cli(c, usage(c, 10), ["status"]) =~ "Reviewer   Grok (grok-4.7)"

    loop = fn [_, mode, ^run, "a1"], env -> {mode, Map.new(env)} end

    settle =
      &FactoryDeliver.settle(
        c.queue,
        run,
        "a1",
        "muse:30b",
        [loop: loop, harness: "grok"] ++ &1
      )

    assert {"abandon", _} = settle.(usage(c, 20, 100))
    assert {"handoff", env} = settle.(usage(c, 100))
    assert JSON.decode!(env["FACTORY_REVIEW_FALLBACK"])["from"] == "grok"
    assert env["FACTORY_REVIEW_HARNESS"] == nil
  end

  test "the launcher selects the Grok adapter and keeps the lock when cleanup is unsure", c do
    bin = Path.join(c.base, "bin")

    [upstream, scratch, work, codex] =
      for d <- ~w(up scratch work codex), do: Path.join(c.base, d)

    for dir <- [bin, Path.join(upstream, "elixir"), scratch, work, codex], do: File.mkdir_p!(dir)

    tool = fn name, body ->
      File.write!(Path.join(bin, name), "#!/bin/bash\n" <> body <> "\n")
      File.chmod!(Path.join(bin, name), 0o755)
    end

    tool.(
      "git",
      "if [ \"$3\" = rev-parse ]; then echo be10a1b79df723d6d7612b5651c8522704dafb2e; fi"
    )

    tool.("node", "exit 0")

    tool.(
      "mise",
      """
      case "$*" in *bin/symphony*)
        echo "$FACTORY_EVAL_CODEX_LAUNCHER" > "$HOME/used"
        echo "$FAKE_RESULT" > "$HOME/grok-result.json";;
      esac
      """
    )

    launch = fn result ->
      System.cmd(
        "bash",
        [Path.join(__DIR__, "run-symphony-eval.sh"), upstream, scratch, work, @id] ++
          ["--i-understand-that-this-will-be-running-without-the-usual-guardrails"],
        env: [
          {"HOME", c.base},
          {"CODEX_HOME", codex},
          {"FACTORY_EVAL_GROK", "1"},
          {"FAKE_RESULT", result},
          {"PATH", bin <> ":/usr/bin:/bin:/usr/sbin:/sbin"}
        ],
        stderr_to_stdout: true
      )
    end

    assert {message, 2} = launch.("{}")
    assert message =~ "fresh Grok settings"
    File.write!(Path.join(c.base, "grok-settings.json"), "{}")
    assert {_, 0} = launch.(~s({"status":"finished","processes_ended":true}))
    assert File.read!(Path.join(c.base, "used")) =~ "grok-worker.sh"
    assert {_, 2} = launch.("{}")
    File.rm!(Path.join(c.base, "grok-result.json"))
    assert {message, _} = launch.(~s({"status":"failed","processes_ended":false}))
    assert message =~ "lock retained"
    assert File.dir?(Path.join(work, ".controller-lock"))
  end
end
