System.put_env("FACTORY_CLI_TEST", "1")

unless Code.ensure_loaded?(FactoryInference),
  do: Code.require_file("factory_inference.exs", __DIR__)

unless Code.ensure_loaded?(FactoryModels), do: Code.require_file("factory_models.exs", __DIR__)
ExUnit.start()

defmodule FactoryInferenceTest do
  use ExUnit.Case, async: false

  setup do
    base = Path.join(System.tmp_dir!(), "factory-inference-#{System.unique_integer([:positive])}")
    File.mkdir_p!(base)
    checkpoint = Path.join(base, "checkpoint.json")
    File.write!(checkpoint, ~s({"task":"keep me"}))
    on_exit(fn -> File.rm_rf!(base) end)
    %{base: base, checkpoint: checkpoint, state: base}
  end

  defp down(_method, _url, _body, _opts), do: {:error, :unavailable}

  defp ollama_agent(mode \\ :normal) do
    {:ok, agent} = Agent.start_link(fn -> %{loaded: MapSet.new(), calls: [], mode: mode} end)
    agent
  end

  defp ollama_transport(agent) do
    fn method, url, body, _opts ->
      Agent.update(agent, fn s -> %{s | calls: s.calls ++ [{method, url, body}]} end)

      cond do
        String.ends_with?(url, "/api/tags") ->
          {:ok, 200,
           %{
             "models" => [
               %{"name" => "qwen:35b", "digest" => "d1"},
               %{"name" => "big:cloud", "digest" => "d2"}
             ]
           }}

        String.ends_with?(url, "/api/ps") ->
          loaded =
            Agent.get(agent, & &1.loaded)
            |> Enum.map(&%{"name" => &1})

          {:ok, 200, %{"models" => loaded}}

        String.ends_with?(url, "/api/generate") ->
          mode = Agent.get(agent, & &1.mode)

          cond do
            body["keep_alive"] == 0 ->
              Agent.update(agent, fn s ->
                %{s | loaded: MapSet.delete(s.loaded, body["model"])}
              end)

              {:ok, 200, %{}}

            mode == :timeout_no_load ->
              {:error, :timeout}

            mode == :timeout_loads ->
              Agent.update(agent, fn s -> %{s | loaded: MapSet.put(s.loaded, body["model"])} end)
              {:error, :timeout}

            true ->
              Agent.update(agent, fn s -> %{s | loaded: MapSet.put(s.loaded, body["model"])} end)
              {:ok, 200, %{"done" => true}}
          end

        String.ends_with?(url, "/v1/chat/completions") ->
          tool_response("qwen:35b")

        true ->
          {:error, {:http, 404}}
      end
    end
  end

  defp mtplx_agent(mode \\ :loaded) do
    {:ok, agent} = Agent.start_link(fn -> %{calls: [], mode: mode} end)
    agent
  end

  defp mtplx_transport(agent) do
    fn method, url, body, _opts ->
      Agent.update(agent, fn s -> %{s | calls: s.calls ++ [{method, url, body}]} end)

      cond do
        String.ends_with?(url, "/v1/models") ->
          models =
            case Agent.get(agent, & &1.mode) do
              :omit_loaded ->
                [%{"id" => "Publisher/Inkling", "owned_by" => "mtplx"}]

              :not_loaded ->
                [%{"id" => "Publisher/Inkling", "owned_by" => "mtplx", "loaded" => false}]

              _ ->
                [
                  %{"id" => "Publisher/Inkling", "owned_by" => "mtplx", "loaded" => true},
                  %{"id" => "other", "owned_by" => "other", "loaded" => true}
                ]
            end

          {:ok, 200, %{"data" => models}}

        String.ends_with?(url, "/health") ->
          {:ok, 200, %{"ok" => true, "model" => "Publisher/Inkling", "loaded" => true}}

        String.ends_with?(url, "/v1/chat/completions") ->
          tool_response("Publisher/Inkling")

        true ->
          {:error, {:http, 404}}
      end
    end
  end

  defp tool_response(model) do
    {:ok, 200,
     %{
       "model" => model,
       "choices" => [
         %{
           "message" => %{
             "tool_calls" => [
               %{"function" => %{"name" => "factory_ping", "arguments" => ~s({"ok": true})}}
             ]
           }
         }
       ]
     }}
  end

  defp calls(agent), do: Agent.get(agent, & &1.calls)

  defp generate_calls(agent),
    do: Enum.filter(calls(agent), fn {_m, url, _b} -> String.ends_with?(url, "/api/generate") end)

  test "endpoints are loopback HTTP only and configured per provider", c do
    assert {:ok, "http://127.0.0.1:11434"} = FactoryInference.endpoint("ollama")
    assert {:ok, "http://127.0.0.1:8000"} = FactoryInference.endpoint("mtplx")

    assert {:ok, "http://127.0.0.1:9999"} =
             FactoryInference.endpoint("ollama",
               inference: %{"ollama" => %{"base_url" => "http://127.0.0.1:9999/"}}
             )

    assert {:error, %{reason: :invalid_endpoint}} =
             FactoryInference.endpoint("ollama", endpoint: "http://example.com:11434")

    assert {:error, %{reason: :invalid_endpoint}} =
             FactoryInference.endpoint("ollama", endpoint: "https://127.0.0.1:11434")

    assert {:error, %{reason: :invalid_endpoint}} =
             FactoryInference.endpoint("ollama", endpoint: "http://user@127.0.0.1:11434")

    assert {:error, %{reason: :unknown_provider}} = FactoryInference.endpoint("cloud")
    refute FactoryInference.valid_model?("../evil")
    refute FactoryInference.valid_model?("a/b/../../c")
    assert FactoryInference.valid_model?("Publisher/Inkling")
    assert c.state
  end

  test "ollama discovery filters cloud models and health reports unavailable", c do
    agent = ollama_agent()
    opts = [state: c.state, transport: ollama_transport(agent)]

    assert {:ok, %{models: [%{"id" => "qwen:35b", "loaded" => false}]}} =
             FactoryInference.discover("ollama", opts)

    assert {:ok, %{status: :ok}} = FactoryInference.health("ollama", opts)

    assert {:error, :unavailable} =
             FactoryInference.discover("ollama", state: c.state, transport: &down/4)

    assert {:error, :unavailable} =
             FactoryInference.health("ollama", state: c.state, transport: &down/4)
  end

  test "ollama cold start loads once, reuse shares, last release unloads", c do
    agent = ollama_agent()
    opts = [state: c.state, transport: ollama_transport(agent)]

    assert {:ok, first} = FactoryInference.prepare("ollama", "qwen:35b", "run-1", opts)
    assert first["cold_start"] and not first["reused"] and first["active_users"] == 1
    assert {:ok, second} = FactoryInference.prepare("ollama", "qwen:35b", "run-2", opts)
    assert second["reused"] and not second["cold_start"] and second["active_users"] == 2
    assert length(generate_calls(agent)) == 1

    assert {:ok, %{unloaded: false, active_users: 1}} =
             FactoryInference.release(first["id"], "run-1", opts)

    assert {:error, %{reason: :not_owner}} = FactoryInference.release(second["id"], "run-1", opts)
    assert {:error, %{reason: :unknown_lease}} = FactoryInference.release("nope", "run-2", opts)

    assert {:ok, %{unloaded: true, active_users: 0}} =
             FactoryInference.release(second["id"], "run-2", opts)

    assert {:ok, %{loaded: false}} = discover_loaded(opts)
  end

  defp discover_loaded(opts) do
    {:ok, %{models: [entry]}} = FactoryInference.discover("ollama", opts)
    {:ok, %{loaded: entry["loaded"]}}
  end

  test "ollama load timeout is reconciled before retry and failure keeps checkpoint", c do
    agent = ollama_agent(:timeout_loads)
    opts = [state: c.state, transport: ollama_transport(agent)]
    assert {:ok, lease} = FactoryInference.prepare("ollama", "qwen:35b", "run-1", opts)
    assert lease["cold_start"]
    assert File.read!(c.checkpoint) =~ "keep me"

    agent2 = ollama_agent(:timeout_no_load)
    opts2 = [state: c.state <> "-2", transport: ollama_transport(agent2)]

    assert {:error, %{reason: :load_timeout, reconciled: false}} =
             FactoryInference.prepare("ollama", "qwen:35b", "run-1", opts2)

    refute File.exists?(FactoryInference.leases_path(opts2))
    assert File.read!(c.checkpoint) =~ "keep me"
    assert length(generate_calls(agent2)) == 1
  end

  test "unload refuses in-use models and works after release", c do
    agent = ollama_agent()
    opts = [state: c.state, transport: ollama_transport(agent)]
    {:ok, lease} = FactoryInference.prepare("ollama", "qwen:35b", "run-1", opts)
    assert {:error, %{reason: :in_use}} = FactoryInference.unload("ollama", "qwen:35b", opts)
    {:ok, _} = FactoryInference.release(lease["id"], "run-1", opts)
    assert {:ok, %{unloaded: true}} = FactoryInference.unload("ollama", "qwen:35b", opts)
  end

  test "mtplx discovery, health, prepare and release never unload or stop the service", c do
    agent = mtplx_agent()
    opts = [state: c.state, transport: mtplx_transport(agent)]

    assert {:ok, %{models: [%{"id" => "Publisher/Inkling", "loaded" => true}]}} =
             FactoryInference.discover("mtplx", opts)

    assert {:ok, %{model: "Publisher/Inkling"}} = FactoryInference.health("mtplx", opts)
    assert {:ok, lease} = FactoryInference.prepare("mtplx", "Publisher/Inkling", "run-1", opts)
    assert lease["reused"] and not lease["cold_start"]
    assert {:ok, %{unloaded: false}} = FactoryInference.release(lease["id"], "run-1", opts)
    assert Enum.all?(calls(agent), fn {method, _, _} -> method == :get end)

    assert {:error, %{reason: :unsupported}} =
             FactoryInference.unload("mtplx", "Publisher/Inkling", opts)
  end

  test "mtplx without loaded flag uses health and unloaded models are refused", c do
    agent = mtplx_agent(:omit_loaded)
    opts = [state: c.state, transport: mtplx_transport(agent)]
    assert {:ok, lease} = FactoryInference.prepare("mtplx", "Publisher/Inkling", "run-1", opts)
    assert lease["provider"] == "mtplx"

    agent2 = mtplx_agent(:not_loaded)
    opts2 = [state: c.state <> "-2", transport: mtplx_transport(agent2)]

    assert {:error, %{reason: :not_loaded}} =
             FactoryInference.prepare("mtplx", "Publisher/Inkling", "run-1", opts2)

    refute File.exists?(FactoryInference.leases_path(opts2))
    assert Enum.all?(calls(agent2), fn {method, _, _} -> method == :get end)
  end

  test "probe records observed provider and model for each backend separately", c do
    agent = ollama_agent()

    assert {:ok, %{provider: "ollama", model: "qwen:35b", tool: "factory_ping"}} =
             FactoryInference.probe("ollama", "qwen:35b",
               state: c.state,
               transport: ollama_transport(agent)
             )

    agent2 = mtplx_agent()

    assert {:ok, %{provider: "mtplx", model: "Publisher/Inkling"}} =
             FactoryInference.probe("mtplx", "Publisher/Inkling",
               state: c.state,
               transport: mtplx_transport(agent2)
             )

    assert {:error, %{reason: :unavailable}} =
             FactoryInference.probe("ollama", "qwen:35b", state: c.state, transport: &down/4)
  end

  test "verify proves ollama cold start, reuse and tool call, then releases all leases", c do
    agent = ollama_agent()
    opts = [state: c.state, transport: ollama_transport(agent)]
    report = FactoryInference.verify("ollama", "qwen:35b", opts)

    assert report["passed"]
    assert report["cold_start"] and report["reused"]
    assert report["observed_model"] == "qwen:35b"
    assert Enum.all?(report["steps"], & &1["ok"])
    assert report["active_users"] == 0
    assert length(generate_calls(agent)) == 2
    assert File.read!(c.checkpoint) =~ "keep me"
  end

  test "verify proves mtplx separately and fails cleanly on an unavailable endpoint", c do
    agent = mtplx_agent()

    report =
      FactoryInference.verify("mtplx", "Publisher/Inkling",
        state: c.state,
        transport: mtplx_transport(agent)
      )

    assert report["passed"] and report["observed_model"] == "Publisher/Inkling"
    assert report["active_users"] == 0

    down_opts = [state: c.state <> "-down", transport: &down/4]
    failed = FactoryInference.verify("ollama", "qwen:35b", down_opts)
    refute failed["passed"]
    assert failed["checkpoint_preserved"]
    refute File.exists?(FactoryInference.leases_path(down_opts))
    assert File.read!(c.checkpoint) =~ "keep me"
  end

  test "a failed probe preserves another owner's lease and checkpoint", c do
    agent = ollama_agent()
    opts = [state: c.state, transport: ollama_transport(agent)]
    {:ok, other} = FactoryInference.prepare("ollama", "qwen:35b", "other-owner", opts)

    text_only = fn method, url, body, transport_opts ->
      if String.ends_with?(url, "/v1/chat/completions") do
        {:ok, 200,
         %{"model" => "qwen:35b", "choices" => [%{"message" => %{"content" => "hello"}}]}}
      else
        ollama_transport(agent).(method, url, body, transport_opts)
      end
    end

    report =
      FactoryInference.verify("ollama", "qwen:35b", Keyword.put(opts, :transport, text_only))

    refute report["passed"]

    assert FactoryInference.leases_path(opts)
           |> FactoryOps.read()
           |> Map.get("leases")
           |> Enum.map(& &1["id"]) == [other["id"]]

    assert File.read!(c.checkpoint) =~ "keep me"
  end

  test "models.json inference endpoints are validated and drive Codex config", c do
    path = Path.join(c.base, "models.json")

    FactoryOps.write!(path, %{
      models: %{"model-qwen" => "qwen:35b"},
      inference: %{
        "ollama" => %{"base_url" => "http://127.0.0.1:11434"},
        "mtplx" => "http://127.0.0.1:8000"
      }
    })

    config = FactoryModels.load!(path)
    assert config.inference["mtplx"] == "http://127.0.0.1:8000"

    FactoryOps.write!(path, %{
      models: %{},
      inference: %{"ollama" => %{"base_url" => "http://example.com"}}
    })

    assert_raise RuntimeError, ~r/"inference"/, fn -> FactoryModels.load!(path) end

    assert FactoryModels.codex_config(%{"model" => "qwen:35b"}) =~
             ~s(base_url = "http://127.0.0.1:11434/v1/")

    assert FactoryModels.codex_config(%{"model" => "Publisher/Inkling"}, provider: "mtplx") =~
             ~s(base_url = "http://127.0.0.1:8000/v1/")

    assert FactoryModels.codex_config(%{"model" => "Publisher/Inkling"}, provider: "mtplx") =~
             ~s(name = "MTPLX")

    File.mkdir_p!(Path.join(c.base, "run"))

    {state, _env} =
      FactoryModels.prepare!(Path.join(c.base, "run"), %{
        "label" => "model-qwen",
        "model" => "qwen:35b",
        "provider" => "mtplx"
      })

    assert state["provider"] == "mtplx"

    assert File.read!(Path.join(c.base, "run/codex-home/config.toml")) =~
             "http://127.0.0.1:8000/v1/"
  end
end
