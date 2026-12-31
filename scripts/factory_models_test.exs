System.put_env("FACTORY_CLI_TEST", "1")
unless Code.ensure_loaded?(FactoryCLI), do: Code.require_file("factory_cli.exs", __DIR__)
ExUnit.start()

defmodule FactoryModelsTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  @id "77777777-7777-7777-7777-777777777777"

  setup do
    base = Path.join(System.tmp_dir!(), "factory-models-#{System.unique_integer([:positive])}")
    File.mkdir_p!(base)
    on_exit(fn -> File.rm_rf!(base) end)
    path = Path.join(base, "models.json")

    FactoryOps.write!(path, %{
      models: %{
        "model-qwen" => "qwen:35b",
        "model-muse" => %{model: "muse:30b", effort: "medium", context: 100_000},
        "model-gone" => "gone:1b",
        "model-cloud" => "big:cloud"
      }
    })

    %{
      base: base,
      path: path,
      queue: Path.join(base, "queue"),
      opts: [path: path, get: &ollama/2, state: base]
    }
  end

  defp ollama("/api/tags", nil) do
    %{
      "models" => [
        %{"name" => "qwen:35b", "digest" => "d1"},
        %{"name" => "muse:30b", "digest" => "d2"},
        %{"name" => "big:cloud", "digest" => "d3"},
        %{"name" => "far:1b", "digest" => "d4", "remote_host" => "https://example.invalid"}
      ]
    }
  end

  defp ollama("/api/show", _), do: %{"parameters" => "top_p  0.9\nnum_ctx   80000"}

  defp row(labels), do: %{"id" => @id, "issue" => "AS-7", "reasons" => [], "labels" => labels}
  defp pick(labels, opts), do: hd(FactoryModels.annotate([row(labels)], opts))

  defp row_priority(labels, priority),
    do: Map.put(row(labels), "priority", priority)

  defp pick_priority(labels, priority, opts),
    do: hd(FactoryModels.annotate([row_priority(labels, priority)], opts))

  test "a label selects its model and no label keeps hosted Codex", c do
    assert %{"local" => %{"model" => "qwen:35b", "label" => "model-qwen", "context" => 80_000}} =
             pick(["factory-run", " Model-Qwen"], c.opts)

    assert pick(["model-muse"], c.opts)["local"]["context"] == 100_000
    plain = row(["factory-run", "docs", "modeling"])
    assert FactoryModels.annotate([plain], get: fn _, _ -> flunk("no lookup") end) == [plain]
  end

  test "effort follows priority and explicit effort wins", c do
    assert FactoryModels.effort_for_priority(1) == "high"
    assert FactoryModels.effort_for_priority(2) == "high"
    assert FactoryModels.effort_for_priority(3) == "medium"
    assert FactoryModels.effort_for_priority(4) == "low"
    assert FactoryModels.effort_for_priority(0) == "low"
    assert FactoryModels.effort_for_priority(nil) == "low"
    assert FactoryModels.effort_for_priority(99) == "low"
    assert FactoryModels.effective_effort("medium", 1) == "medium"
    assert FactoryModels.effective_effort(nil, 1) == "high"
    assert FactoryModels.effective_effort("bogus", 3) == "medium"

    FactoryOps.write!(c.path, %{
      models: %{"model-qwen" => "qwen:35b"},
      codex: %{model: "gpt-6.1-terra"}
    })

    for {priority, effort} <- [{1, "high"}, {2, "high"}, {3, "medium"}, {4, "low"}, {0, "low"}] do
      assert pick_priority(["model-codex"], priority, c.opts)["cloud"]["effort"] == effort
      assert pick_priority([], priority, c.opts)["cloud"]["effort"] == effort
    end

    assert pick_priority(["model-codex"], nil, c.opts)["cloud"]["effort"] == "low"

    FactoryOps.write!(c.path, %{
      models: %{"model-qwen" => "qwen:35b"},
      codex: %{model: "gpt-6.1-terra", effort: "medium"}
    })

    assert pick_priority(["model-codex"], 1, c.opts)["cloud"]["effort"] == "medium"
    assert FactoryModels.load!(c.path).codex["effort"] == "medium"

    for bad <- [%{"codex" => %{"effort" => "max"}}, %{"codex" => %{"effort" => 6}}] do
      FactoryOps.write!(c.path, bad)
      assert_raise RuntimeError, ~r/"codex" takes/, fn -> FactoryModels.load!(c.path) end
    end
  end

  test "local models default to xhigh unless effort is explicit", c do
    assert pick(["model-qwen"], c.opts)["local"]["effort"] == "xhigh"
    assert pick(["model-muse"], c.opts)["local"]["effort"] == "medium"
    assert FactoryModels.local_effort(%{"model" => "qwen:35b"}) == "xhigh"

    assert FactoryModels.local_effort(%{"model" => "muse:30b", "effort" => "medium"}) ==
             "medium"

    assert FactoryModels.codex_config(%{"model" => "qwen:35b"}) =~
             ~s(model_reasoning_effort = "xhigh")

    assert FactoryModels.codex_config(%{"model" => "muse:30b", "effort" => "medium"}) =~
             ~s(model_reasoning_effort = "medium")
  end

  test "a hosted run applies the resolved effort", c do
    FactoryOps.write!(c.path, %{
      models: %{"model-qwen" => "qwen:35b"},
      codex: %{model: "gpt-6.1-terra"}
    })

    cloud = pick_priority(["model-codex"], 1, c.opts)["cloud"]
    {state, env} = FactoryModels.prepare_cloud!(c.base, cloud, 900)
    assert state == %{"harness" => "codex", "model" => "gpt-6.1-terra", "effort" => "high"}
    assert {~c"FACTORY_EVAL_CODEX_EFFORT", ~c"high"} in env
    assert {~c"FACTORY_EVAL_CODEX_MODEL", ~c"gpt-6.1-terra"} in env
  end

  test "unknown, conflicting and unavailable models are skipped", c do
    for {labels, opts, reason} <- [
          {["model-other"], c.opts, "Unknown model label"},
          {["model:qwen"], c.opts, "Unknown model label"},
          {["model-qwen", "model-muse"], c.opts, "Conflicting"},
          {["model-gone"], c.opts, "does not have gone:1b"},
          {["model-cloud"], c.opts, "does not have big:cloud"},
          {["model-qwen"], [path: c.path, get: fn _, _ -> nil end], "not running"},
          {["model-qwen"], [path: c.path <> ".none", get: &ollama/2], "Unknown model label"}
        ] do
      rows = FactoryModels.annotate([row(labels)], opts)
      refute Map.has_key?(hd(rows), "local")
      assert [found] = hd(rows)["reasons"]
      assert found =~ reason

      assert :idle =
               FactoryQueue.run_once!(c.queue, "/u", fn -> rows end, fn _ -> flunk("ran") end)
    end

    assert FactoryQueue.dispatches(c.queue) == []
    refute Map.has_key?(FactoryModels.installed(&ollama/2), "far:1b")

    File.write!(c.path, "{")
    assert [reason] = pick(["model-qwen"], c.opts)["reasons"]
    assert reason =~ "models.json"
    assert {:wait, _} = FactoryModels.reviewer(c.opts)
  end

  test "invalid configuration is rejected", c do
    for config <- [
          %{"model-x" => "x"},
          %{"models" => %{"x" => "x"}},
          %{"models" => %{"model-x" => ~s(x"\ny)}},
          %{"models" => %{"model-x" => %{"model" => "x", "effort" => "max"}}},
          %{"models" => %{"model-x" => %{"model" => "x", "base_url" => "http://example.com"}}}
        ] do
      FactoryOps.write!(c.path, config)
      assert_raise RuntimeError, fn -> FactoryModels.load!(c.path) end
    end
  end

  test "local runs ignore hosted deferral and get an hour", c do
    File.mkdir_p!(c.queue)

    FactoryOps.write!(Path.join(c.queue, "deferral.json"), %{
      "until" => System.os_time(:second) + 600,
      "until_text" => "later"
    })

    hosted = %{"id" => "88888888-8888-8888-8888-888888888888", "issue" => "AS-8", "reasons" => []}
    rows = FactoryModels.annotate([hosted, row(["model-qwen"])], c.opts)

    launch = fn opts ->
      assert opts.timeout == 3600 and opts.local["model"] == "qwen:35b"
      :ok
    end

    assert {:ready_for_review, "AS-7", _} =
             FactoryQueue.run_once!(c.queue, "/u", fn -> rows end, launch)

    assert FactoryDeliver.review_wait?(c.queue, :hosted)
    refute FactoryDeliver.review_wait?(c.queue, {:local, "muse:30b"})
    assert FactoryDeliver.review_wait?(c.queue, {:wait, "x"})
  end

  test "each local run gets a private credential-free Codex home", c do
    local = pick(["model-muse"], c.opts)["local"]
    {state, env} = FactoryModels.prepare!(c.base, local)
    home = Path.join(c.base, "codex-home")

    assert state == %{
             "model" => "muse:30b",
             "effort" => "medium",
             "model_label" => "model-muse",
             "provider" => "ollama",
             "codex_home" => home
           }

    assert {~c"CODEX_HOME", String.to_charlist(home)} in env
    assert {~c"FACTORY_MODEL_LABEL", ~c"model-muse"} in env
    assert File.ls!(home) == ["config.toml"]
    config = File.read!(Path.join(home, "config.toml"))
    assert config =~ ~s(model = "muse:30b")
    assert config =~ ~s(base_url = "http://127.0.0.1:11434/v1/")
    assert config =~ ~s(model_reasoning_effort = "medium")
    assert config =~ "model_auto_compact_token_limit = 75000"
    assert_raise File.Error, fn -> FactoryModels.prepare!(c.base, local) end
  end

  test "a local reviewer is used only after it passes a trial", c do
    assert FactoryModels.reviewer(c.opts) == :hosted
    assert {"FACTORY_REVIEW_BASE_URL", nil} in FactoryModels.reviewer_env(:hosted)
    assert_raise RuntimeError, ~r/Set "reviewer"/, fn -> FactoryModels.trial!(c.opts) end

    FactoryOps.write!(c.path, %{reviewer: "muse:30b"})
    assert {:wait, reason} = FactoryModels.reviewer(c.opts)
    assert reason =~ "factory models trial"
    assert_raise RuntimeError, fn -> FactoryModels.reviewer_env({:wait, reason}) end

    failing = fn _, _ -> %{"passed" => false, "reason" => "nope"} end

    assert_raise RuntimeError, ~r/nope/, fn ->
      FactoryModels.trial!([run: failing] ++ c.opts)
    end

    assert {:wait, _} = FactoryModels.reviewer(c.opts)

    passing = fn "muse:30b", env ->
      assert {"FACTORY_REVIEW_BASE_URL", "http://127.0.0.1:11434/v1/"} in env
      assert {"CODEX_HOME", Path.join(c.base, "reviewer-home")} in env
      %{"passed" => true}
    end

    ctx = %{queue: c.queue, service: c.base, config: %{}, models: [run: passing] ++ c.opts}
    assert capture_io(fn -> FactoryCLI.main(["models", "trial"], ctx) end) =~ "muse:30b passed"
    assert FactoryModels.reviewer(c.opts) == {:local, "muse:30b"}
    assert capture_io(fn -> FactoryCLI.main(["models"], ctx) end) =~ "Reviewer: muse:30b"
    assert capture_io(fn -> FactoryCLI.main(["status"], ctx) end) =~ "muse:30b"

    changed = fn _, _ -> %{"models" => [%{"name" => "muse:30b", "digest" => "new"}]} end
    assert {:wait, _} = FactoryModels.reviewer(Keyword.put(c.opts, :get, changed))
    assert {:wait, _} = FactoryModels.reviewer(Keyword.put(c.opts, :get, fn _, _ -> nil end))
  end
end
