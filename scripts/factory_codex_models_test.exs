System.put_env("FACTORY_CLI_TEST", "1")
unless Code.ensure_loaded?(FactoryCLI), do: Code.require_file("factory_cli.exs", __DIR__)
ExUnit.start()

defmodule FactoryCodexModelsTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  @id "77777777-7777-7777-7777-777777777777"
  @codex %{model: "gpt-6.1-terra", reviewer: "gpt-6.2-sol"}
  @config %{
    models: %{"model-muse" => "muse:30b"},
    fallback: "model-muse",
    codex: @codex,
    grok: %{}
  }

  setup do
    base = Path.join(System.tmp_dir!(), "factory-codex-#{System.unique_integer([:positive])}")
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

  defp usage(c, used) do
    reading = %{"windows" => [%{"used" => used, "resets_at" => c.reset}]}
    [read: fn _ -> reading end] ++ c.opts
  end

  defp row(labels),
    do: %{"id" => @id, "issue" => "AS-980", "reasons" => [], "labels" => ["factory-run" | labels]}

  defp pick(c, labels \\ []), do: hd(FactoryModels.annotate([row(labels)], c.opts))
  defp route(c, used), do: hd(FactoryQueue.route(c.queue, [pick(c)], usage(c, used)))

  defp cli(c, args) do
    ctx = %{queue: c.queue, service: c.base, config: %{}, models: usage(c, 10)}
    capture_io(fn -> FactoryCLI.main(args, ctx) end)
  end

  test "the codex block is validated", c do
    for bad <- [
          "gpt-6.1-terra",
          %{model: "muse:30b"},
          %{reviewer: 6},
          %{effort: "max"},
          %{effort: 6}
        ] do
      FactoryOps.write!(c.path, %{codex: bad})
      assert_raise RuntimeError, ~r/"codex" takes/, fn -> FactoryModels.load!(c.path) end
    end

    FactoryOps.write!(c.path, %{codex: %{reviewer: "gpt-6.2-sol"}})
    assert pick(c)["cloud"] == %{"harness" => "codex", "label" => "hosted", "effort" => "low"}
    assert FactoryModels.reviewer(c.opts) == {:codex, "gpt-6.2-sol"}

    FactoryOps.write!(c.path, %{codex: %{model: "gpt-6.1-terra"}})
    assert FactoryModels.reviewer(c.opts) == :hosted
  end

  test "a hosted run pins and records the configured model", c do
    assert pick(c, ["model-codex"])["cloud"]["model"] == "gpt-6.1-terra"
    assert pick(c, ["model-grok"])["cloud"]["model"] == "grok-4.7"
    assert pick(c, ["model-muse"])["local"]["model"] == "muse:30b"

    chosen = route(c, 10)

    launch = fn opts ->
      assert opts.timeout == 900
      File.mkdir_p!(opts.root)
      {state, env} = FactoryRun.model_setup!(opts.root, opts)
      assert state == %{"harness" => "codex", "model" => "gpt-6.1-terra", "effort" => "low"}
      assert {~c"FACTORY_EVAL_CODEX_MODEL", ~c"gpt-6.1-terra"} in env
      assert {~c"FACTORY_EVAL_CODEX_EFFORT", ~c"low"} in env
      # Launch through a real port, the way the supervisor does.
      log = Path.join(opts.root, "env.log")
      script = ~S(echo "$FACTORY_EVAL_CODEX_MODEL")
      assert 0 = FactoryRun.supervise!("/bin/sh", ["-c", script], 10_000, log, env)
      assert File.read!(log) == "gpt-6.1-terra\n"
      assert {~c"FACTORY_MODEL_LABEL", ~c"hosted"} in env
      FactoryOps.write!(Path.join(opts.root, "run.json"), state)
    end

    assert {:ready_for_review, _, _} =
             FactoryQueue.run_once!(c.queue, "/u", fn -> [chosen] end, launch)

    assert cli(c, ["show", "AS-980"]) =~ "Model      gpt-6.1-terra"
  end

  test "other runs clear the pinned model", c do
    moved = route(c, 95)
    assert %{"from" => "codex", "label" => "hosted"} = moved["fallback"]
    refute moved["cloud"]

    for opts <- [
          %{local: moved["local"], fallback: moved["fallback"]},
          %{cloud: pick(c, ["model-grok"])["cloud"], timeout: 900},
          %{cloud: %{"harness" => "codex", "label" => "hosted"}, timeout: 900},
          %{}
        ] do
      {_, env} = FactoryRun.model_setup!(c.base, opts)
      assert {~c"FACTORY_EVAL_CODEX_MODEL", false} in env
    end
  end

  test "reviews use the configured model and still fall back", c do
    FactoryModels.trial!([run: fn _, _ -> %{"passed" => true} end] ++ c.opts)
    choice = FactoryDeliver.choose(c.queue, nil, usage(c, 10))
    assert %{reviewer: {:codex, "gpt-6.2-sol"}, spare: "muse:30b", harness: "codex"} = choice
    env = Map.new(FactoryModels.reviewer_env(choice.reviewer))
    assert env["FACTORY_REVIEWER_MODEL"] == "gpt-6.2-sol"
    assert is_nil(env["FACTORY_REVIEW_BASE_URL"]) and is_nil(env["FACTORY_REVIEW_HARNESS"])
    refute FactoryDeliver.review_wait?(c.queue, choice.reviewer)

    assert %{reviewer: {:local, "muse:30b"}, move: %{"from" => "codex"}} =
             FactoryDeliver.choose(c.queue, nil, usage(c, 95))

    assert FactoryDeliver.review_wait?(c.queue, choice.reviewer)

    assert_raise RuntimeError, ~r/need no trial/, fn ->
      FactoryModels.trial!([name: "codex"] ++ c.opts)
    end

    FactoryOps.write!(c.path, Map.put(@config, :reviewer, "grok"))
    assert {:wait, why} = FactoryModels.reviewer(c.opts)
    assert why =~ "grok-4.7"
  end

  test "the CLI shows the configured models", c do
    models = cli(c, ["models"])
    assert models =~ "No model label: hosted Codex (gpt-6.1-terra)"
    assert models =~ "model-grok: Grok (grok-4.7)"
    assert models =~ "Reviewer: hosted Codex (gpt-6.2-sol)"

    for config <- [@config, %{codex: @codex}] do
      FactoryOps.write!(c.path, config)
      status = cli(c, ["status"])
      assert status =~ "Default    hosted Codex (gpt-6.1-terra)"
      assert status =~ "Reviewer   hosted Codex (gpt-6.2-sol)"
    end
  end

  test "factory models shows the effort that will be used", c do
    models = cli(c, ["models"])
    assert models =~ "No model label: hosted Codex (gpt-6.1-terra) (effort by priority)"
    assert models =~ "model-muse: muse:30b (available, effort xhigh)"
    assert models =~ "Reviewer: hosted Codex (gpt-6.2-sol) (effort low)"

    FactoryOps.write!(c.path, %{codex: %{model: "gpt-6.1-terra", effort: "high"}})
    models = cli(c, ["models"])
    assert models =~ "No model label: hosted Codex (gpt-6.1-terra) (effort high)"
  end
end
