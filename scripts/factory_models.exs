unless Code.ensure_loaded?(FactoryOps), do: Code.require_file("factory_ops.exs", __DIR__)
unless Code.ensure_loaded?(FactoryUsage), do: Code.require_file("factory_usage.exs", __DIR__)

unless Code.ensure_loaded?(FactoryInference),
  do: Code.require_file("factory_inference.exs", __DIR__)

defmodule FactoryModels do
  @moduledoc """
  Label-selected local Ollama models. A local model label either resolves to
  its installed model or holds the issue back. One configured local model can
  stand in for cloud harnesses that are out of usage (ADR 0008). Unlabeled
  issues run on hosted Codex unless "default" selects Grok (ADR 0009).
  An optional "codex" block pins the hosted Codex worker and reviewer models.
  Inference endpoints for Ollama and MTPLX come from an optional
  "inference" block (ADR 0014); the harness stays Codex either way.
  """

  @ollama "http://127.0.0.1:11434"
  @label ~r/\Amodel-[a-z0-9][a-z0-9._-]*\z/
  @model ~r|\A[a-zA-Z0-9][a-zA-Z0-9._:-]*(?:/[a-zA-Z0-9][a-zA-Z0-9._:-]*){0,2}\z|
  @codex_model ~r/\A(?:gpt|codex|o[0-9])[a-z0-9.-]{0,60}\z/
  @efforts ~w(none minimal low medium high xhigh)
  @local_effort "xhigh"
  @timeout 3600
  @reserved %{"model-grok" => "grok", "model-codex" => "codex"}
  @grok %{
    "model" => "grok-4.7",
    "effort" => nil,
    "max_turns" => 100,
    "timeout" => 1200
  }

  def path,
    do:
      System.get_env("FACTORY_MODELS_FILE") ||
        Path.join(System.user_home!(), ".software-factory/models.json")

  def base_url, do: @ollama <> "/v1/"
  def timeout, do: @timeout
  def configured?(path \\ path()), do: File.lstat(path) != {:error, :enoent}

  # Cloud effort by Linear priority: 1 Urgent and 2 High use high, 3 Medium
  # uses medium, and 4 Low, 0 (no priority), or missing/invalid uses low.
  def effort_for_priority(1), do: "high"
  def effort_for_priority(2), do: "high"
  def effort_for_priority(3), do: "medium"
  def effort_for_priority(_priority), do: "low"

  # An explicit per-model effort wins; otherwise effort follows priority.
  def effective_effort(explicit, _priority)
      when is_binary(explicit) and explicit in @efforts,
      do: explicit

  def effective_effort(_explicit, priority), do: effort_for_priority(priority)

  # Local models are free except wall-clock time, so they default to xhigh.
  def local_effort(%{"effort" => effort}) when effort in @efforts, do: effort
  def local_effort(_entry), do: @local_effort

  def model_labels(labels) do
    for label <- labels || [],
        is_binary(label),
        name = label |> String.trim() |> String.downcase(),
        Regex.match?(~r/\Amodel[-_:\/]/, name),
        uniq: true,
        do: name
  end

  # --- Configuration ---

  def load!(path \\ path()) do
    if configured?(path) do
      config = FactoryOps.read(path)

      unless is_map(config) and
               Map.keys(config) --
                 ~w(models reviewer fallback cutoffs default codex grok inference) == [] and
               is_map(Map.get(config, "models", %{})),
             do:
               raise(
                 ~s(models.json must be an object with "models" and optional "default", "codex", "grok", "reviewer", "fallback", "cutoffs", and "inference".)
               )

      models =
        Map.new(Map.get(config, "models", %{}), fn {label, entry} ->
          unless Regex.match?(@label, label),
            do: raise("models.json label #{inspect(label)} must look like model-name.")

          if Map.has_key?(@reserved, label),
            do: raise("models.json label #{label} is reserved for a cloud harness.")

          {label, entry!(entry)}
        end)

      default = Map.get(config, "default", "codex")

      unless default in FactoryUsage.harnesses(),
        do: raise(~s(models.json "default" must be "codex" or "grok".))

      {review_harness, reviewer} =
        case config["reviewer"] do
          nil -> {"codex", nil}
          harness when harness in ["codex", "grok"] -> {harness, nil}
          other -> {"codex", entry!(other)["model"]}
        end

      grok =
        if "grok" in [default, review_harness] or Map.has_key?(config, "grok"),
          do: grok!(Map.get(config, "grok", %{}))

      codex = codex!(Map.get(config, "codex", %{}))
      inference = inference!(Map.get(config, "inference", %{}))
      fallback = config["fallback"]

      unless is_nil(fallback) or (is_binary(fallback) and Map.has_key?(models, fallback)),
        do: raise(~s(models.json "fallback" must name one of its model labels.))

      cutoffs = Map.get(config, "cutoffs", %{})

      unless is_map(cutoffs) and
               Enum.all?(cutoffs, fn {harness, value} ->
                 harness in FactoryUsage.harnesses() and is_number(value) and value > 0 and
                   value <= 100
               end),
             do: raise(~s(models.json "cutoffs" maps a cloud harness to a percent from 1 to 100.))

      %{
        models: models,
        reviewer: reviewer,
        fallback: fallback,
        cutoffs: cutoffs,
        default: default,
        review_harness: review_harness,
        codex: codex,
        grok: grok,
        inference: inference
      }
    else
      %{
        models: %{},
        reviewer: nil,
        fallback: nil,
        cutoffs: %{},
        default: "codex",
        review_harness: "codex",
        codex: %{},
        grok: nil,
        inference: %{}
      }
    end
  end

  # Endpoints are loopback HTTP only and are prepared by the controller
  # (FactoryInference), never by a sandboxed worker.
  defp inference!(inference) when is_map(inference) do
    unless Map.keys(inference) -- ~w(ollama mtplx) == [] and
             Enum.all?(inference, fn {provider, entry} ->
               case entry do
                 url when is_binary(url) ->
                   match?({:ok, _}, FactoryInference.validate_endpoint(url, provider))

                 %{"base_url" => url, "load_timeout_ms" => timeout} when is_binary(url) ->
                   match?({:ok, _}, FactoryInference.validate_endpoint(url, provider)) and
                     is_integer(timeout) and timeout in 1_000..600_000

                 %{"base_url" => url} when is_binary(url) ->
                   match?({:ok, _}, FactoryInference.validate_endpoint(url, provider))

                 %{"load_timeout_ms" => timeout} ->
                   is_integer(timeout) and timeout in 1_000..600_000

                 %{} ->
                   true

                 _ ->
                   false
               end
             end),
           do:
             raise(
               ~s(models.json "inference" maps "ollama" and "mtplx" to a loopback "base_url" and optional "load_timeout_ms" 1000-600000.)
             )

    inference
  end

  defp inference!(_), do: raise(~s(models.json "inference" must be an object.))

  # Cloud harnesses this install uses.
  def harnesses(%{grok: nil}), do: ["codex"]
  def harnesses(_config), do: ["grok", "codex"]

  def harness_text(%{grok: %{"model" => model}}, "grok"), do: "Grok (#{model})"
  def harness_text(%{codex: %{"model" => model}}, _harness), do: "hosted Codex (#{model})"
  def harness_text(_config, _harness), do: "hosted Codex"

  defp codex!(entry) do
    unless is_map(entry) and Map.keys(entry) -- ~w(model reviewer effort) == [] and
             Enum.all?(Map.take(entry, ~w(model reviewer)), fn {_key, value} ->
               is_binary(value) and Regex.match?(@codex_model, value)
             end) and entry["effort"] in [nil | @efforts],
           do:
             raise(
               ~s(models.json "codex" takes a "model", a "reviewer", and an "effort", each model a Codex model such as gpt-6.1-terra and effort one of #{Enum.join(@efforts, ", ")}.)
             )

    entry
  end

  defp grok!(entry) when is_map(entry) do
    grok = Map.merge(@grok, entry)

    unless Map.keys(entry) -- Map.keys(@grok) == [] and is_binary(grok["model"]) and
             Regex.match?(~r/\Agrok-[a-z0-9][a-z0-9.-]{0,40}\z/, grok["model"]) and
             grok["effort"] in [nil | ~w(low medium high xhigh)] and
             is_integer(grok["max_turns"]) and grok["max_turns"] in 1..1000 and
             is_integer(grok["timeout"]) and grok["timeout"] in 120..3600,
           do:
             raise(
               ~s(models.json "grok" takes a grok-* "model", "effort", "max_turns" 1-1000, and "timeout" 120-3600.)
             )

    grok
  end

  defp grok!(_), do: raise(~s(models.json "grok" must be an object.))

  def fallback_model(%{fallback: nil}), do: nil
  def fallback_model(%{fallback: label, models: models}), do: models[label]["model"]

  defp entry!(model) when is_binary(model), do: entry!(%{"model" => model})

  defp entry!(%{"model" => model} = entry) when is_binary(model) do
    context = entry["context"]

    unless Map.keys(entry) -- ~w(model effort context) == [] and Regex.match?(@model, model) and
             byte_size(model) <= 200 and entry["effort"] in [nil | @efforts] and
             (is_nil(context) or (is_integer(context) and context in 4096..4_000_000)),
           do: raise("models.json has an invalid entry for #{inspect(model)}.")

    entry
  end

  defp entry!(_), do: raise("models.json entries must name an Ollama model.")

  # --- Ollama ---

  # Installed local models as %{name => digest}, or nil when Ollama is down.
  def installed(get \\ &http/2) do
    case get.("/api/tags", nil) do
      %{"models" => models} when is_list(models) ->
        for %{"name" => name} = m <- models,
            is_binary(name),
            # Ollama cloud models forward prompts off this Mac.
            m["remote_host"] in [nil, ""] and m["remote_model"] in [nil, ""] and
              not Regex.match?(~r/[:-]cloud\z/, name),
            into: %{},
            do: {name, m["digest"] || ""}

      _ ->
        nil
    end
  end

  defp context(model, get) do
    with %{"parameters" => text} when is_binary(text) <- get.("/api/show", %{"model" => model}),
         [_, size] <- Regex.run(~r/^num_ctx\s+([0-9]+)/m, text),
         size when size in 4096..4_000_000 <- String.to_integer(size) do
      size
    else
      _ -> nil
    end
  end

  def http(route, body) do
    args =
      ~w(-q -fs --noproxy * --max-time 5) ++
        if(body, do: ["--data-binary", JSON.encode!(body)], else: []) ++ [@ollama <> route]

    case System.cmd("curl", args, env: [{"LINEAR_API_KEY", nil}], stderr_to_stdout: true) do
      {out, 0} ->
        case JSON.decode(out) do
          {:ok, value} -> value
          _ -> nil
        end

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  # --- Selection ---

  # Annotate eligible queue rows with "local", a cloud "harness", or a reason to skip.
  def annotate(rows, opts \\ []) do
    path = opts[:path] || path()
    open? = &(&1["reasons"] == [])

    if Enum.any?(rows, &(open?.(&1) and model_labels(&1["labels"]) != [])) or
         (Enum.any?(rows, open?) and configured?(path)) do
      config =
        try do
          {:ok, load!(path)}
        rescue
          error -> {:error, Exception.message(error)}
        end

      get = opts[:get] || (&http/2)

      local? =
        Enum.any?(rows, fn row ->
          open?.(row) and
            Enum.any?(model_labels(row["labels"]), &(not Map.has_key?(@reserved, &1)))
        end)

      available = if local? and match?({:ok, _}, config), do: installed(get)

      Enum.map(rows, fn row ->
        case {row["reasons"], model_labels(row["labels"])} do
          {[], []} ->
            case config do
              {:ok, %{default: "grok"} = config} -> cloud(row, "grok", "hosted", config)
              {:ok, %{default: "codex"} = config} -> cloud(row, "codex", "hosted", config)
              # Routing reports an invalid configuration.
              _ -> row
            end

          {[], [label]} when is_map_key(@reserved, label) ->
            case {config, @reserved[label]} do
              {{:error, reason}, _} ->
                %{row | "reasons" => [reason]}

              {{:ok, %{grok: nil}}, "grok"} ->
                %{
                  row
                  | "reasons" => [
                      ~s(Grok is not set up. Add "grok": {} to ~/.software-factory/models.json.)
                    ]
                }

              {{:ok, config}, harness} ->
                cloud(row, harness, label, config)
            end

          {[], [_ | _] = labels} ->
            case select(labels, config, available) do
              {:ok, local} ->
                local = Map.put_new_lazy(local, "context", fn -> context(local["model"], get) end)
                Map.put(row, "local", local)

              {:skip, reason} ->
                %{row | "reasons" => [reason]}
            end

          _ ->
            row
        end
      end)
    else
      rows
    end
  end

  defp cloud(row, harness, label, config) do
    choice = %{"harness" => harness, "label" => label}

    choice =
      if harness == "grok",
        do:
          choice
          |> Map.merge(config.grok)
          |> Map.put("effort", effective_effort(config.grok["effort"], row["priority"]))
          |> Map.put("cutoff", FactoryUsage.cutoff("grok", config.cutoffs)),
        else:
          choice
          |> Map.merge(Map.take(config.codex, ["model"]))
          |> Map.put("effort", effective_effort(config.codex["effort"], row["priority"]))

    Map.merge(row, %{"harness" => harness, "cloud" => choice})
  end

  # The configured fallback as {:ok, local} or {:skip, reason}.
  def fallback(%{fallback: label} = config, opts \\ []) do
    get = opts[:get] || (&http/2)

    with {:ok, local} <- select([label], {:ok, config}, installed(get)) do
      {:ok, Map.put_new_lazy(local, "context", fn -> context(local["model"], get) end)}
    end
  end

  defp select([_, _ | _] = labels, _, _),
    do: {:skip, "Conflicting model labels: #{Enum.join(labels, ", ")}. Keep one."}

  defp select(_, {:error, reason}, _), do: {:skip, reason}

  defp select([label], {:ok, %{models: models}}, available) do
    case models[label] do
      nil ->
        {:skip, "Unknown model label #{label}. Add it to ~/.software-factory/models.json."}

      %{"model" => model} = entry ->
        cond do
          is_nil(available) ->
            {:skip, "Ollama is not running, so #{model} is unavailable."}

          not Map.has_key?(available, model) ->
            {:skip, "Ollama does not have #{model} installed."}

          true ->
            {:ok, entry |> Map.put("label", label) |> Map.put("effort", local_effort(entry))}
        end
    end
  end

  # --- Per-run cloud settings ---

  def prepare_cloud!(root, %{"harness" => harness, "label" => label} = choice, timeout) do
    unless label == "hosted" or @reserved[label] == harness, do: raise("Invalid model label")

    env = [
      {~c"FACTORY_MODEL_LABEL", String.to_charlist(label)},
      {~c"FACTORY_EVAL_LOCAL_MODEL", false}
    ]

    case harness do
      "codex" ->
        # Name each variable once. A port keeps the last of two entries.
        env = [{~c"FACTORY_EVAL_GROK", false} | env]
        validated = codex!(Map.take(choice, ["model", "effort"]))
        effort = validated["effort"] || "low"

        state =
          %{"harness" => "codex", "effort" => effort}
          |> then(fn state ->
            if model = validated["model"], do: Map.put(state, "model", model), else: state
          end)

        model_env =
          if model = validated["model"],
            do: [{~c"FACTORY_EVAL_CODEX_MODEL", String.to_charlist(model)}],
            else: [{~c"FACTORY_EVAL_CODEX_MODEL", false}]

        {state,
         [
           {~c"FACTORY_EVAL_CODEX_EFFORT", String.to_charlist(effort)}
         ] ++ model_env ++ env}

      "grok" ->
        grok = grok!(Map.take(choice, Map.keys(@grok)))
        cutoff = choice["cutoff"] || FactoryUsage.cutoff("grok")

        unless is_number(cutoff) and cutoff > 0 and cutoff <= 100,
          do: raise("Invalid Grok cutoff")

        # The adapter stops first, so it can confirm cleanup before the supervisor gives up.
        FactoryOps.write!(Path.join(root, "grok-settings.json"), %{
          "model" => grok["model"],
          "effort" => grok["effort"],
          "max_turns" => grok["max_turns"],
          "cutoff" => cutoff,
          "deadline" => System.os_time(:second) + timeout - min(60, div(timeout, 2))
        })

        state =
          %{"harness" => "grok", "model" => grok["model"]}
          |> then(fn state ->
            if grok["effort"], do: Map.put(state, "effort", grok["effort"]), else: state
          end)

        {state,
         [
           {~c"FACTORY_EVAL_GROK", ~c"1"},
           {~c"FACTORY_EVAL_CODEX_MODEL", false},
           {~c"FACTORY_EVAL_CODEX_EFFORT", false}
         ] ++ env}
    end
  end

  # nil for a usable Grok subscription login, or the problem.
  def grok_login(opts \\ []) do
    case opts[:grok_login] do
      nil ->
        case System.cmd("node", [Path.join(__DIR__, "grok-session.mjs"), "login"],
               env: [{"LINEAR_API_KEY", nil}],
               stderr_to_stdout: true
             ) do
          {out, 0} -> JSON.decode!(out)["problem"]
          _ -> "The Grok login could not be checked"
        end

      check ->
        check.()
    end
  rescue
    _ -> "The Grok login could not be checked"
  end

  # --- Per-run Codex home ---

  # `bound` is the label the issue carried when the controller chose this model.
  def prepare!(root, %{"label" => label} = local, bound \\ nil) do
    bound = bound || label
    {provider, local} = Map.pop(local, "provider", "ollama")
    {inference, local} = Map.pop(local, "inference", %{})

    unless provider in FactoryInference.providers() and is_map(inference),
      do: raise("Invalid inference provider")

    entry = entry!(Map.reject(Map.delete(local, "label"), fn {_, v} -> is_nil(v) end))
    entry = Map.put(entry, "effort", local_effort(entry))

    unless Regex.match?(@label, label) and (bound == "hosted" or Regex.match?(@label, bound)),
      do: raise("Invalid model label")

    home = Path.join(root, "codex-home")
    File.mkdir!(home)
    File.chmod!(home, 0o700)
    config = Path.join(home, "config.toml")

    File.write!(config, codex_config(entry, provider: provider, inference: inference), [
      :write,
      :exclusive
    ])

    File.chmod!(config, 0o600)

    state = %{
      "model" => entry["model"],
      "effort" => entry["effort"],
      "model_label" => label,
      "provider" => provider,
      "codex_home" => home
    }

    env =
      for {name, value} <- [
            {"CODEX_HOME", home},
            {"FACTORY_EVAL_LOCAL_MODEL", entry["model"]},
            {"FACTORY_MODEL_LABEL", bound}
          ],
          do: {String.to_charlist(name), String.to_charlist(value)}

    env =
      [
        {~c"FACTORY_EVAL_GROK", false},
        {~c"FACTORY_EVAL_CODEX_MODEL", false},
        {~c"FACTORY_EVAL_CODEX_EFFORT", false}
      ] ++ env

    {state, env}
  end

  def codex_config(%{"model" => model} = entry, opts \\ []) do
    context = entry["context"]
    effort = local_effort(entry)
    provider = opts[:provider] || "ollama"

    {:ok, endpoint} =
      FactoryInference.endpoint(provider, inference: opts[:inference] || %{})

    [
      ~s(model = "#{model}"),
      ~s(model_provider = "local"),
      ~s(cli_auth_credentials_store = "file"),
      ~s(web_search = "disabled"),
      ~s(model_reasoning_effort = "#{effort}"),
      context && "model_context_window = #{context}",
      context && "model_auto_compact_token_limit = #{div(context * 3, 4)}",
      "",
      "[model_providers.local]",
      ~s(name = "#{if provider == "mtplx", do: "MTPLX", else: "Ollama"}"),
      ~s(base_url = "#{endpoint}/v1/"),
      ~s(wire_api = "responses"),
      "requires_openai_auth = false",
      "request_max_retries = 2",
      "stream_max_retries = 2",
      "stream_idle_timeout_ms = 1200000",
      ""
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  # Rewrite the report in place so validation and cleanup read the same content.
  # The worker's original stays beside the run record.
  def tidy_report(root, workspace) do
    path = Path.join(workspace, ".factory-worker-report.json")

    with {:ok, %{type: :regular, size: size}} when size in 1..16_384 <- File.lstat(path),
         %{} = report <- FactoryOps.read(path),
         tidy when tidy != report <- flatten_report(report) do
      FactoryOps.write!(Path.join(root, "report.raw.json"), report)
      FactoryOps.write!(path, tidy)
    end

    :ok
  end

  # Local models often write lists or line breaks in free-text report fields.
  # Fold those into one line. The usual validation still applies afterward.
  def flatten_report(report) do
    Enum.reduce(~w(summary tests improvement), report, fn key, acc ->
      case acc do
        %{^key => value} ->
          text = flatten(value)
          %{acc | key => if(key == "improvement" and text == "", do: "none", else: text)}

        _ ->
          acc
      end
    end)
  end

  defp flatten(nil), do: ""
  defp flatten(value) when is_binary(value), do: value |> String.split() |> Enum.join(" ")
  defp flatten(value) when is_number(value) or is_boolean(value), do: to_string(value)
  defp flatten(value) when is_list(value), do: join_flat(Enum.map(value, &flatten/1), "; ")

  defp flatten(value) when is_map(value),
    do: join_flat(for({k, v} <- Enum.sort(value), do: "#{flatten(k)}: #{flatten(v)}"), ", ")

  defp join_flat(parts, separator), do: parts |> Enum.reject(&(&1 == "")) |> Enum.join(separator)

  # --- Reviewers ---

  # :hosted (Codex), {:codex, model}, {:grok, model}, {:local, model}, or {:wait, reason}.
  def reviewer(opts \\ []) do
    case load!(opts[:path] || path()) do
      %{review_harness: "grok", grok: %{"model" => model}} -> grok_qualified(model, opts)
      %{reviewer: nil, codex: %{"reviewer" => model}} -> {:codex, model}
      %{reviewer: nil} -> :hosted
      %{reviewer: model} -> qualified(model, opts)
    end
  rescue
    error -> {:wait, Exception.message(error)}
  end

  def grok_qualified(model, opts \\ []) do
    trial = FactoryOps.read(trial_path("grok:" <> model, opts)) || %{}

    if trial["model"] == model and trial["harness"] == "grok",
      do: {:grok, model},
      else: {:wait, "Reviewer #{model} needs a passing trial: factory models trial grok"}
  end

  # {:local, model} once this exact model build passed a trial, else {:wait, reason}.
  def qualified(model, opts \\ []) do
    available = installed(opts[:get] || (&http/2))
    trial = FactoryOps.read(trial_path(model, opts)) || legacy_trial(model, opts)

    cond do
      is_nil(available) ->
        {:wait, "Ollama is not running, so reviewer #{model} is unavailable."}

      not Map.has_key?(available, model) ->
        {:wait, "Ollama does not have reviewer #{model} installed."}

      trial["model"] != model or trial["digest"] != available[model] ->
        {:wait, "Reviewer #{model} needs a passing trial: factory models trial #{model}"}

      true ->
        {:local, model}
    end
  end

  def reviewer_env(choice, opts \\ [])

  def reviewer_env(:hosted, _opts),
    do: [
      {"FACTORY_REVIEW_BASE_URL", nil},
      {"FACTORY_REVIEWER_MODEL", nil},
      {"FACTORY_REVIEW_HARNESS", nil}
    ]

  def reviewer_env({:codex, model}, _opts),
    do: [
      {"FACTORY_REVIEW_BASE_URL", nil},
      {"FACTORY_REVIEWER_MODEL", model},
      {"FACTORY_REVIEW_HARNESS", nil}
    ]

  def reviewer_env({:grok, model}, _opts),
    do: [
      {"FACTORY_REVIEW_BASE_URL", nil},
      {"FACTORY_REVIEWER_MODEL", model},
      {"FACTORY_REVIEW_HARNESS", "grok"}
    ]

  def reviewer_env({:local, model}, opts) do
    home = Path.join(opts[:state] || FactoryOps.state_root(), "reviewer-home")
    File.mkdir_p!(home)
    File.chmod!(home, 0o700)

    if File.exists?(Path.join(home, "auth.json")),
      do: raise("The local reviewer home must not hold hosted credentials.")

    [
      {"FACTORY_REVIEW_BASE_URL", base_url()},
      {"FACTORY_REVIEWER_MODEL", model},
      {"FACTORY_REVIEW_HARNESS", nil},
      {"CODEX_HOME", home}
    ]
  end

  def reviewer_env({:wait, reason}, _opts), do: raise(reason)

  # Qualify the named model or label, else the configured or fallback reviewer.
  def trial!(opts \\ []) do
    config = load!(opts[:path] || path())
    grok = config.grok && config.grok["model"]

    if grok &&
         (opts[:name] in ["grok", "model-grok", grok] or
            (is_nil(opts[:name]) and config.review_harness == "grok")) do
      grok_trial!(grok, config, opts)
    else
      if opts[:name] && opts[:name] in ["codex", "model-codex", config.codex["reviewer"]],
        do: raise("Hosted Codex reviewers need no trial.")

      if opts[:name] in ["grok", "model-grok"],
        do: raise(~s(Grok is not set up. Add "grok": {} to ~/.software-factory/models.json.))

      local_trial!(config, opts)
    end
  end

  defp grok_trial!(model, config, opts) do
    if problem = grok_login(opts), do: raise(problem)
    queue = Path.join(opts[:state] || FactoryOps.state_root(), "queue")
    answer = FactoryUsage.check(queue, "grok", Keyword.put(opts, :cutoffs, config.cutoffs))
    unless FactoryUsage.available?(answer), do: raise(answer["reason"])

    receipt = trial_path("grok:" <> model, opts)
    File.rm(receipt)
    pass_trial!(model, {:grok, model}, opts)
    save_trial!(receipt, %{"model" => model, "harness" => "grok"})
  end

  defp local_trial!(config, opts) do
    model =
      case opts[:name] do
        nil -> config.reviewer || fallback_model(config)
        name -> get_in(config.models, [name, "model"]) || entry!(name)["model"]
      end ||
        raise(~s(Set "reviewer" in ~/.software-factory/models.json first, or name a model.))

    available = installed(opts[:get] || (&http/2)) || raise("Ollama is not running.")
    digest = available[model] || raise("Ollama does not have #{model} installed.")
    receipt = trial_path(model, opts)
    File.rm(receipt)
    if legacy_trial(model, opts) != %{}, do: File.rm(legacy_path(opts))
    pass_trial!(model, {:local, model}, opts)
    save_trial!(receipt, %{"model" => model, "digest" => digest})
  end

  defp pass_trial!(model, choice, opts) do
    env = reviewer_env(choice, opts)
    result = (opts[:run] || (&run_trial/2)).(model, env)

    unless result["passed"] == true,
      do: raise("#{model} failed the reviewer trial: #{result["reason"]}")
  end

  defp save_trial!(receipt, fields) do
    File.mkdir_p!(Path.dirname(receipt))
    File.chmod!(Path.dirname(receipt), 0o700)

    FactoryOps.write!(
      receipt,
      Map.put(fields, "passed_at", DateTime.to_iso8601(DateTime.utc_now()))
    )
  end

  defp run_trial(model, env) do
    FactoryOps.awake(fn ->
      case System.cmd("node", [Path.join(__DIR__, "review-trial.mjs"), model],
             env: [{"LINEAR_API_KEY", nil} | env],
             stderr_to_stdout: true
           ) do
        {out, 0} -> JSON.decode!(out)
        {out, _} -> %{"passed" => false, "reason" => String.trim(out)}
      end
    end)
  end

  # One receipt per reviewer. The single receipt from earlier releases still counts.
  defp trial_path(model, opts) do
    key = :crypto.hash(:sha256, model) |> Base.encode16(case: :lower) |> binary_part(0, 16)
    Path.join([opts[:state] || FactoryOps.state_root(), "reviewer-trials", key <> ".json"])
  end

  defp legacy_path(opts),
    do: Path.join(opts[:state] || FactoryOps.state_root(), "reviewer-trial.json")

  defp legacy_trial(model, opts) do
    case FactoryOps.read(legacy_path(opts)) do
      %{"model" => ^model} = trial -> trial
      _ -> %{}
    end
  end
end
