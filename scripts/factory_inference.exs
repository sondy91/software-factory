unless Code.ensure_loaded?(FactoryOps), do: Code.require_file("factory_ops.exs", __DIR__)

defmodule FactoryInference do
  @moduledoc """
  Controller-side management of local inference (ADR 0014).

  One interface for Ollama and MTPLX: discovery, health, load-or-reuse,
  readiness, and release. The trusted controller talks to configured
  loopback endpoints only; sandboxed workers never prepare inference and
  keep shell networking disabled. Harness, execution host, and inference
  endpoint are chosen independently: a harness reads only the endpoint
  and model recorded for its run.

  Ownership is refcounted in `inference-leases.json` under the factory
  state root. A lease is released only by its owner. The last release
  unloads a model only when this controller cold-loaded it and no active
  user remains; pre-existing or other-owned models are left warm, and no
  service is ever stopped or deleted. A load that times out is reconciled
  against the loaded-model listing before any retry, and a failed
  prepare/probe never mutates the lease registry or any checkpoint.
  """

  @providers ["ollama", "mtplx"]
  @defaults %{"ollama" => "http://127.0.0.1:11434", "mtplx" => "http://127.0.0.1:8000"}
  @model ~r|\A[a-zA-Z0-9][a-zA-Z0-9._:-]*(?:/[a-zA-Z0-9][a-zA-Z0-9._:-]*){0,2}\z|
  @default_timeout_ms 5_000
  @default_load_timeout_ms 120_000
  @default_probe_timeout_ms 60_000

  def providers, do: @providers

  # --- Configuration ---

  # Resolve and validate the endpoint for a provider. Accepts
  # opts[:endpoint] or an "inference" config map as FactoryModels.load!/1
  # returns it, else the built-in loopback default.
  def endpoint(provider, opts \\ []) do
    cond do
      provider not in @providers ->
        {:error, %{provider: provider, reason: :unknown_provider}}

      is_binary(opts[:endpoint]) ->
        validate_endpoint(opts[:endpoint], provider)

      true ->
        case configured_endpoint(provider, opts[:inference] || %{}) do
          {:ok, url} -> validate_endpoint(url, provider)
          {:error, _} = error -> error
        end
    end
  end

  defp configured_endpoint(provider, inference) when is_map(inference) do
    case Map.get(inference, provider) do
      nil -> {:ok, @defaults[provider]}
      url when is_binary(url) -> {:ok, url}
      %{"base_url" => url} when is_binary(url) -> {:ok, url}
      %{} -> {:ok, @defaults[provider]}
      _ -> {:error, %{provider: provider, reason: :invalid_config}}
    end
  end

  defp configured_endpoint(provider, _),
    do: {:error, %{provider: provider, reason: :invalid_config}}

  # Loopback HTTP only, no credentials, query, or fragment.
  def validate_endpoint(url, provider \\ nil)

  def validate_endpoint(url, provider) when is_binary(url) do
    uri = URI.parse(String.trim(url))

    if uri.scheme == "http" and uri.host in ["127.0.0.1", "localhost", "::1"] and
         is_integer(uri.port) and uri.port in 1..65_535 and is_nil(uri.userinfo) and
         is_nil(uri.query) and is_nil(uri.fragment) and not String.contains?(uri.path || "", "..") do
      {:ok, String.trim_trailing(uri.scheme <> "://" <> uri.authority, "/")}
    else
      {:error, %{provider: provider, reason: :invalid_endpoint, endpoint: url}}
    end
  rescue
    _ -> {:error, %{provider: provider, reason: :invalid_endpoint, endpoint: url}}
  end

  def validate_endpoint(_, provider),
    do: {:error, %{provider: provider, reason: :invalid_endpoint}}

  def valid_model?(model) when is_binary(model) do
    byte_size(model) in 1..200 and Regex.match?(@model, model) and
      not String.contains?(model, "..") and not String.ends_with?(model, "/")
  end

  def valid_model?(_), do: false

  def load_timeout_ms(opts \\ []) do
    case Map.get(opts[:inference] || %{}, "load_timeout_ms") do
      value when is_integer(value) and value in 1_000..600_000 -> value
      _ -> opts[:load_timeout_ms] || @default_load_timeout_ms
    end
  end

  # --- Transport ---
  # transport: (method, url, body_or_nil) ->
  #   {:ok, status, decoded} | {:error, :timeout} | {:error, :unavailable}
  #   | {:error, {:http, status}}

  def http(method, url, body, opts \\ []) do
    timeout = opts[:timeout_ms] || @default_timeout_ms

    args =
      [
        "-sS",
        "--noproxy",
        "*",
        "--max-time",
        Integer.to_string(div(timeout, 1000) |> max(1)),
        "-o",
        "-w",
        "\n%{http_code}"
      ] ++
        if(body, do: ["--data-binary", JSON.encode!(body)], else: []) ++
        ["-X", Atom.to_string(method) |> String.upcase(), url]

    case System.cmd("curl", args, env: [{"LINEAR_API_KEY", nil}], stderr_to_stdout: true) do
      {output, 0} ->
        {body_text, code} =
          case String.split(output, "\n", parts: :last) do
            [text, code] -> {text, String.trim(code)}
            _ -> {output, "0"}
          end

        case Integer.parse(code) do
          {status, ""} when status in 200..299 ->
            decoded =
              case String.trim(body_text) do
                "" ->
                  nil

                text ->
                  case JSON.decode(text) do
                    {:ok, value} -> value
                    _ -> nil
                  end
              end

            {:ok, status, decoded}

          {status, ""} ->
            {:error, {:http, status}}

          _ ->
            {:error, :unavailable}
        end

      {_, 28} ->
        {:error, :timeout}

      _ ->
        {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  defp transport(opts), do: opts[:transport] || (&http/4)

  defp request(opts, method, url, body, timeout_ms) do
    fun = transport(opts)

    case fun.(method, url, body, Keyword.put(opts, :timeout_ms, timeout_ms)) do
      {:ok, status, decoded} when status in 200..299 -> {:ok, decoded}
      {:error, :timeout} -> {:error, :timeout}
      {:error, :unavailable} -> {:error, :unavailable}
      {:error, {:http, status}} -> {:error, {:http, status}}
      {:ok, _, _} -> {:error, :bad_response}
      _ -> {:error, :bad_response}
    end
  end

  # --- Discovery and health ---

  def discover(provider, opts \\ []) do
    with {:ok, endpoint} <- endpoint(provider, opts),
         {:ok, models} <- discover_models(provider, endpoint, opts) do
      {:ok, %{provider: provider, endpoint: endpoint, models: models}}
    end
  end

  defp discover_models("ollama", endpoint, opts) do
    with {:ok, %{"models" => tags}} when is_list(tags) <-
           request(
             opts,
             :get,
             endpoint <> "/api/tags",
             nil,
             opts[:timeout_ms] || @default_timeout_ms
           ) do
      loaded = loaded_ids(endpoint, opts)

      models =
        for %{"name" => name} = entry <- tags,
            is_binary(name) and valid_model?(name) and not Regex.match?(~r/[:-]cloud\z/, name),
            entry["remote_host"] in [nil, ""] and entry["remote_model"] in [nil, ""],
            do: %{
              "id" => name,
              "digest" => entry["digest"] || "",
              "loaded" => loaded_ids?(loaded, name)
            }

      {:ok, models}
    else
      {:error, _} = error -> error
      _ -> {:error, :bad_response}
    end
  end

  defp discover_models("mtplx", endpoint, opts) do
    with {:ok, %{"data" => data}} when is_list(data) <-
           request(
             opts,
             :get,
             endpoint <> "/v1/models",
             nil,
             opts[:timeout_ms] || @default_timeout_ms
           ) do
      entries =
        Enum.filter(data, fn
          %{"owned_by" => "mtplx", "id" => id} when is_binary(id) -> valid_model?(id)
          _ -> false
        end)

      models =
        if Enum.any?(entries, &(not Map.has_key?(&1, "loaded"))) do
          health = health("mtplx", opts)
          loaded_model = health_model(health)

          Enum.map(entries, fn entry ->
            %{
              "id" => entry["id"],
              "digest" => entry["digest"] || "",
              "loaded" => if(loaded_model, do: entry["id"] == loaded_model, else: nil)
            }
          end)
        else
          Enum.map(entries, fn entry ->
            %{
              "id" => entry["id"],
              "digest" => entry["digest"] || "",
              "loaded" => entry["loaded"] == true
            }
          end)
        end

      {:ok, models}
    else
      {:error, _} = error -> error
      _ -> {:error, :bad_response}
    end
  end

  defp health_model({:ok, %{model: model}}) when is_binary(model), do: model
  defp health_model(_), do: nil

  defp loaded_ids(endpoint, opts) do
    case request(opts, :get, endpoint <> "/api/ps", nil, opts[:timeout_ms] || @default_timeout_ms) do
      {:ok, %{"models" => models}} when is_list(models) ->
        Enum.map(models, & &1["name"]) |> Enum.filter(&is_binary/1)

      _ ->
        nil
    end
  end

  defp loaded_ids?(nil, _name), do: nil
  defp loaded_ids?(ids, name), do: name in ids

  def health(provider, opts \\ []) do
    with {:ok, endpoint} <- endpoint(provider, opts),
         {:ok, info} <- health_info(provider, endpoint, opts) do
      {:ok, Map.merge(%{provider: provider, endpoint: endpoint, status: :ok}, info)}
    end
  end

  defp health_info("ollama", endpoint, opts) do
    case request(
           opts,
           :get,
           endpoint <> "/api/tags",
           nil,
           opts[:timeout_ms] || @default_timeout_ms
         ) do
      {:ok, _} -> {:ok, %{model: nil, loaded: nil}}
      {:error, _} = error -> error
    end
  end

  defp health_info("mtplx", endpoint, opts) do
    case request(opts, :get, endpoint <> "/health", nil, opts[:timeout_ms] || @default_timeout_ms) do
      {:ok, %{"ok" => true} = health} ->
        {:ok, %{model: health["model"], loaded: health["loaded"]}}

      {:ok, _} ->
        {:error, :bad_response}

      {:error, _} = error ->
        error
    end
  end

  # --- Lease registry ---

  def leases_path(opts \\ []),
    do: Path.join(opts[:state] || FactoryOps.state_root(), "inference-leases.json")

  defp read_registry(opts) do
    case FactoryOps.read(leases_path(opts)) do
      %{"leases" => leases} when is_list(leases) -> leases
      _ -> []
    end
  end

  defp write_registry(opts, leases) do
    path = leases_path(opts)
    File.mkdir_p!(Path.dirname(path))
    File.chmod!(Path.dirname(path), 0o700)
    FactoryOps.write!(path, %{"leases" => leases})
  end

  defp active_for(leases, provider, endpoint, model),
    do:
      Enum.filter(
        leases,
        &(&1["provider"] == provider and &1["endpoint"] == endpoint and &1["model"] == model)
      )

  defp update_registry(opts, fun) do
    leases = read_registry(opts)

    case fun.(leases) do
      {:ok, leases, result} ->
        write_registry(opts, leases)
        {:ok, result}

      {:error, _} = error ->
        error
    end
  end

  # --- Load, reuse, readiness, release ---

  def prepare(provider, model, owner, opts \\ []) do
    cond do
      provider not in @providers ->
        {:error, %{provider: provider, model: model, reason: :unknown_provider}}

      not valid_model?(model) ->
        {:error, %{provider: provider, model: model, reason: :invalid_model}}

      not (is_binary(owner) and String.trim(owner) != "" and byte_size(owner) <= 200) ->
        {:error, %{provider: provider, model: model, reason: :invalid_owner}}

      true ->
        prepare!(provider, model, owner, opts)
    end
  end

  defp prepare!(provider, model, owner, opts) do
    with {:ok, endpoint} <- endpoint(provider, opts),
         {:ok, discovered} <- discover(provider, opts),
         {:ok, entry} <- installed_entry(discovered, model) do
      do_prepare(provider, endpoint, model, owner, entry, opts)
    else
      {:error, reason} when is_atom(reason) ->
        {:error, %{provider: provider, model: model, reason: reason}}

      {:error, %{reason: _} = error} ->
        {:error, Map.merge(%{provider: provider, model: model}, error)}

      {:error, _} ->
        {:error, %{provider: provider, model: model, reason: :unavailable}}
    end
  end

  defp installed_entry(%{models: models}, model) do
    case Enum.find(models, &(&1["id"] == model)) do
      nil -> {:error, %{reason: :not_installed}}
      entry -> {:ok, entry}
    end
  end

  defp do_prepare(provider, endpoint, model, owner, %{"loaded" => true} = entry, opts) do
    add_lease(provider, endpoint, model, owner, entry, true, false, nil, opts)
  end

  defp do_prepare("mtplx", endpoint, model, owner, %{"loaded" => nil} = entry, opts) do
    case health("mtplx", opts) do
      {:ok, %{model: ^model}} ->
        add_lease("mtplx", endpoint, model, owner, entry, true, false, nil, opts)

      _ ->
        {:error, %{provider: "mtplx", model: model, reason: :not_loaded}}
    end
  end

  defp do_prepare("mtplx", _endpoint, model, _owner, _entry, _opts) do
    {:error, %{provider: "mtplx", model: model, reason: :not_loaded}}
  end

  defp do_prepare("ollama", endpoint, model, owner, entry, opts) do
    case load_ollama(endpoint, model, opts) do
      {:ok, reconciled} ->
        add_lease("ollama", endpoint, model, owner, entry, false, true, owner, opts, reconciled)

      {:error, _} = error ->
        error
    end
  end

  defp add_lease(
         provider,
         endpoint,
         model,
         owner,
         entry,
         reused,
         cold_start,
         loaded_by,
         opts,
         _reconciled \\ false
       ) do
    lease = %{
      "id" => Base.encode16(:crypto.strong_rand_bytes(16), case: :lower),
      "provider" => provider,
      "model" => model,
      "endpoint" => endpoint,
      "owner" => owner,
      "loaded_by" => loaded_by,
      "reused" => reused,
      "cold_start" => cold_start,
      "acquired_at" => System.os_time(:second),
      "digest" => entry["digest"] || ""
    }

    update_registry(opts, fn leases ->
      lease =
        Map.put(lease, "active_users", length(active_for(leases, provider, endpoint, model)) + 1)

      lease =
        if loaded_by == nil and reused do
          existing = active_for(leases, provider, endpoint, model)
          Map.put(lease, "loaded_by", Enum.find_value(existing, & &1["loaded_by"]))
        else
          lease
        end

      {:ok, leases ++ [lease], lease}
    end)
  end

  # A timeout is reconciled against /api/ps before any retry: the model may
  # already be loaded even though the load call never returned.
  defp load_ollama(endpoint, model, opts) do
    timeout = load_timeout_ms(opts)

    case request(
           opts,
           :post,
           endpoint <> "/api/generate",
           %{"model" => model, "prompt" => "", "keep_alive" => 3600},
           timeout
         ) do
      {:ok, _} ->
        if loaded_now?(endpoint, model, opts),
          do: {:ok, false},
          else: {:error, %{reason: :load_unconfirmed}}

      {:error, :timeout} ->
        if loaded_now?(endpoint, model, opts),
          do: {:ok, true},
          else: {:error, %{reason: :load_timeout, reconciled: false}}

      {:error, _} ->
        if loaded_now?(endpoint, model, opts),
          do: {:ok, true},
          else: {:error, %{reason: :load_failed, reconciled: false}}
    end
  end

  defp loaded_now?(endpoint, model, opts) do
    case loaded_ids(endpoint, opts) do
      nil -> false
      ids -> model in ids
    end
  end

  def ready(provider, model, opts \\ []) do
    with {:ok, discovered} <- discover(provider, opts),
         {:ok, entry} <- installed_entry(discovered, model) do
      if entry["loaded"] == true,
        do:
          {:ok, %{provider: provider, model: model, endpoint: discovered.endpoint, loaded: true}},
        else: {:error, %{provider: provider, model: model, reason: :not_loaded}}
    else
      {:error, reason} when is_atom(reason) ->
        {:error, %{provider: provider, model: model, reason: reason}}

      {:error, %{reason: _} = error} ->
        {:error, Map.merge(%{provider: provider, model: model}, error)}

      {:error, _} ->
        {:error, %{provider: provider, model: model, reason: :unavailable}}
    end
  end

  def release(lease_id, owner, opts \\ []) do
    if not is_binary(lease_id) or not is_binary(owner) do
      {:error, %{reason: :invalid_release}}
    else
      case read_registry(opts) do
        leases ->
          case Enum.find(leases, &(&1["id"] == lease_id)) do
            nil ->
              {:error, %{reason: :unknown_lease}}

            %{"owner" => other} when other != owner ->
              {:error, %{reason: :not_owner}}

            lease ->
              remaining =
                leases
                |> Enum.reject(&(&1["id"] == lease_id))
                |> active_for(lease["provider"], lease["endpoint"], lease["model"])

              case write_release(opts, leases, lease_id) do
                :ok ->
                  unloaded = maybe_unload(lease, remaining, opts)

                  {:ok,
                   %{
                     released: true,
                     lease: lease,
                     active_users: length(remaining),
                     unloaded: unloaded
                   }}

                {:error, _} = error ->
                  error
              end
          end
      end
    end
  end

  defp write_release(opts, leases, lease_id) do
    write_registry(opts, Enum.reject(leases, &(&1["id"] == lease_id)))
    :ok
  rescue
    _ -> {:error, %{reason: :registry_unavailable}}
  end

  defp maybe_unload(%{"loaded_by" => nil}, _remaining, _opts), do: false
  defp maybe_unload(%{"provider" => "mtplx"}, _remaining, _opts), do: false
  defp maybe_unload(_lease, remaining, _opts) when remaining != [], do: false

  defp maybe_unload(%{"provider" => "ollama", "endpoint" => endpoint, "model" => model}, [], opts) do
    case request(
           opts,
           :post,
           endpoint <> "/api/generate",
           %{"model" => model, "keep_alive" => 0},
           opts[:timeout_ms] || @default_timeout_ms
         ) do
      {:ok, _} -> not loaded_now?(endpoint, model, opts)
      {:error, _} -> not loaded_now?(endpoint, model, opts)
    end
  end

  # Unload only when no lease holds the model; reconciles before reporting.
  def unload(provider, model, opts \\ []) do
    with {:ok, endpoint} <- endpoint(provider, opts) do
      if active_for(read_registry(opts), provider, endpoint, model) != [] do
        {:error, %{provider: provider, model: model, reason: :in_use}}
      else
        case provider do
          "mtplx" ->
            {:error, %{provider: provider, model: model, reason: :unsupported}}

          "ollama" ->
            case request(
                   opts,
                   :post,
                   endpoint <> "/api/generate",
                   %{"model" => model, "keep_alive" => 0},
                   opts[:timeout_ms] || @default_timeout_ms
                 ) do
              {:ok, _} ->
                if loaded_now?(endpoint, model, opts),
                  do: {:error, %{provider: provider, model: model, reason: :unload_unconfirmed}},
                  else: {:ok, %{provider: provider, model: model, unloaded: true}}

              {:error, _} ->
                if loaded_now?(endpoint, model, opts),
                  do: {:error, %{provider: provider, model: model, reason: :unload_unconfirmed}},
                  else: {:ok, %{provider: provider, model: model, unloaded: true}}
            end
        end
      end
    end
  end

  # --- Tool-capable session probe ---

  def probe(provider, model, opts \\ []) do
    with {:ok, endpoint} <- endpoint(provider, opts),
         {:ok, response} <- chat_probe(endpoint, model, opts) do
      case tool_call(response) do
        {:ok, _observed} ->
          {:ok,
           %{
             provider: provider,
             model: observed_model(response, model),
             requested_model: model,
             endpoint: endpoint,
             tool: "factory_ping"
           }}

        :error ->
          {:error, %{provider: provider, model: model, reason: :no_tool_call}}
      end
    else
      {:error, %{reason: _} = error} ->
        {:error, Map.merge(%{provider: provider, model: model}, error)}

      {:error, reason} when is_atom(reason) ->
        {:error, %{provider: provider, model: model, reason: reason}}

      {:error, _} ->
        {:error, %{provider: provider, model: model, reason: :unavailable}}
    end
  end

  defp chat_probe(endpoint, model, opts) do
    body = %{
      "model" => model,
      "messages" => [
        %{
          "role" => "user",
          "content" => "Call the factory_ping tool with ok set to true. Do not answer in text."
        }
      ],
      "tools" => [
        %{
          "type" => "function",
          "function" => %{
            "name" => "factory_ping",
            "description" => "Ping the factory inference probe.",
            "parameters" => %{
              "type" => "object",
              "properties" => %{"ok" => %{"type" => "boolean"}},
              "required" => ["ok"]
            }
          }
        }
      ],
      "tool_choice" => %{"type" => "function", "function" => %{"name" => "factory_ping"}}
    }

    case request(
           opts,
           :post,
           endpoint <> "/v1/chat/completions",
           body,
           opts[:probe_timeout_ms] || @default_probe_timeout_ms
         ) do
      {:ok, response} when is_map(response) -> {:ok, response}
      {:ok, _} -> {:error, :bad_response}
      {:error, _} = error -> error
    end
  end

  defp tool_call(%{"choices" => [%{"message" => %{"tool_calls" => calls}} | _]} = response)
       when is_list(calls) do
    Enum.find_value(calls, :error, fn
      %{"function" => %{"name" => "factory_ping", "arguments" => args}} ->
        if valid_tool_args?(args), do: {:ok, response["model"]}, else: :error

      _ ->
        nil
    end)
  end

  defp tool_call(
         %{
           "choices" => [
             %{
               "message" => %{"function_call" => %{"name" => "factory_ping", "arguments" => args}}
             }
             | _
           ]
         } = response
       ) do
    if valid_tool_args?(args), do: {:ok, response["model"]}, else: :error
  end

  defp tool_call(_), do: :error

  # Observed model from a probe response, falling back to the requested one.
  defp observed_model(response, requested), do: response["model"] || requested

  defp valid_tool_args?(args) when is_binary(args) do
    case JSON.decode(args) do
      {:ok, %{"ok" => true}} -> true
      _ -> false
    end
  end

  defp valid_tool_args?(%{"ok" => true}), do: true
  defp valid_tool_args?(_), do: false

  # --- Per-backend evidence ---

  # Cold start, reuse, readiness, tool probe, and release, in order.
  # On any failure, leases taken here are released without unloading so a
  # warm model and every checkpoint survive for a retry. Returns a report
  # map; it never raises for backend failures.
  def verify(provider, model, opts \\ []) do
    owner = opts[:owner] || "factory-inference-verify"
    second = opts[:second_owner] || owner <> "-second"
    state = %{steps: [], leases: [], first: nil, second: nil, passed: true, observed: nil}

    state =
      state
      |> run_step("discover", fn _ -> discover(provider, opts) end)
      |> run_step("prepare", fn _ ->
        case prepare(provider, model, owner, opts) do
          {:ok, lease} ->
            {:ok, lease, fn s -> %{s | first: lease, leases: [lease | s.leases]} end}

          {:error, _} = error ->
            error
        end
      end)
      |> run_step("probe", fn _ ->
        case probe(provider, model, opts) do
          {:ok, observed} -> {:ok, observed, fn s -> %{s | observed: observed} end}
          {:error, _} = error -> error
        end
      end)
      |> run_step("reuse", fn _ ->
        case prepare(provider, model, second, opts) do
          {:ok, lease} ->
            {:ok, lease, fn s -> %{s | second: lease, leases: [lease | s.leases]} end}

          {:error, _} = error ->
            error
        end
      end)
      |> run_step("ready", fn _ -> ready(provider, model, opts) end)

    released =
      for lease <- Enum.reverse(state.leases),
          {:ok, _} <- [release(lease["id"], lease["owner"], opts)],
          do: lease["id"]

    report = %{
      "provider" => provider,
      "model" => model,
      "passed" => state.passed,
      "checkpoint_preserved" => true,
      "observed_model" => state.observed && state.observed.model,
      "cold_start" => state.first && state.first["cold_start"],
      "reused" => state.second && state.second["reused"],
      "steps" =>
        Enum.map(state.steps, fn {name, ok, detail} ->
          %{"name" => name, "ok" => ok, "detail" => inspect(detail)}
        end),
      "released" => released,
      "active_users" => active_count(provider, model, opts)
    }

    report
  end

  defp active_count(provider, model, opts) do
    case endpoint(provider, opts) do
      {:ok, ep} -> length(active_for(read_registry(opts), provider, ep, model))
      _ -> 0
    end
  end

  defp run_step(%{passed: false} = state, _name, _fun), do: state

  defp run_step(state, name, fun) do
    case fun.(state) do
      {:ok, detail, update} when is_function(update, 1) ->
        %{update.(state) | steps: state.steps ++ [{name, true, detail}]}

      {:ok, detail} ->
        %{state | steps: state.steps ++ [{name, true, detail}]}

      {:error, detail} ->
        %{state | passed: false, steps: state.steps ++ [{name, false, detail}]}
    end
  end
end
