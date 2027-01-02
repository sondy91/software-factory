unless Code.ensure_loaded?(WorkerAccess), do: Code.require_file("worker_access.exs", __DIR__)
unless Code.ensure_loaded?(FactoryOps), do: Code.require_file("factory_ops.exs", __DIR__)
unless Code.ensure_loaded?(FactoryModels), do: Code.require_file("factory_models.exs", __DIR__)

unless Code.ensure_loaded?(FactoryRunState),
  do: Code.require_file("factory_run_state.exs", __DIR__)

unless Code.ensure_loaded?(FactoryLaunch),
  do: Code.require_file("factory_launch.exs", __DIR__)

for {flag, file, module} <- [
      {"FACTORY_PREPARE_TEST", "prepare_factory_run.exs", FactoryPrepare},
      {"FACTORY_HANDOFF_TEST", "commit_factory_result.exs", FactoryCommit},
      {"FACTORY_PUBLISH_TEST", "publish_factory_result.exs", FactoryPublish}
    ] do
  System.put_env(flag, "1")
  unless Code.ensure_loaded?(module), do: Code.require_file(file, __DIR__)
end

unless Code.ensure_loaded?(FactoryHexIntake) do
  System.put_env("FACTORY_HEX_INTAKE_TEST", "1")

  try do
    Code.require_file("factory_hex_intake.exs", __DIR__)
  after
    System.delete_env("FACTORY_HEX_INTAKE_TEST")
  end
end

defmodule FactoryRun do
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @issue_url ~r/\Ahttps:\/\/linear\.app\/austins-personal-workspace\/issue\/(AS-[0-9]+)(?:\/[a-z0-9-]+)?\z/
  @sensitive ~r/(?:lin_api_|gh[pousr]_|github_pat_|(?<![A-Za-z0-9])sk-[A-Za-z0-9]|bearer\s+|-----BEGIN |[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})/i
  @factory_root Path.dirname(__DIR__)

  def codex_home! do
    home =
      case System.get_env("HOME") do
        nil -> raise("HOME is required to resolve the default CODEX_HOME")
        "" -> raise("HOME is required to resolve the default CODEX_HOME")
        value -> value
      end

    resolved =
      case System.get_env("CODEX_HOME") do
        value when value in [nil, ""] -> Path.join(home, ".software-factory/codex")
        value -> value
      end

    unless Path.type(resolved) == :absolute and File.dir?(resolved) and
             resolved != Path.join(home, ".codex"),
           do:
             raise(
               "Use an existing absolute, dedicated CODEX_HOME directory (default: ~/.software-factory/codex). Do not use ~/.codex; authenticate the dedicated profile first."
             )

    System.put_env("CODEX_HOME", resolved)
    resolved
  end

  def start!(opts) do
    %{
      issue_id: issue_id,
      issue_url: url,
      repo: repo,
      base: base,
      upstream: upstream,
      root: root,
      timeout: timeout
    } = opts

    issue = if is_binary(url), do: Regex.run(@issue_url, url)

    unless is_binary(issue_id) and Regex.match?(@uuid, issue_id) and not is_nil(issue) and
             is_binary(root) and Path.type(root) == :absolute and is_binary(upstream) and
             Path.type(upstream) == :absolute and is_integer(timeout) and timeout in 10..3600,
           do:
             raise(
               "Provide an issue UUID and URL, absolute upstream and new run paths, and timeout of 10–3600 seconds"
             )

    if System.get_env("LINEAR_API_KEY") in [nil, ""], do: raise("LINEAR_API_KEY is required")

    codex_home!()
    expected_issue = Enum.at(issue, 1)

    mode_args = if Map.get(opts, :queue, false), do: ["--queue-mode"], else: []
    local = opts[:local]
    fallback = opts[:fallback]
    cloud = opts[:cloud]

    if match?(%{"harness" => "grok"}, cloud) and opts[:hex_project],
      do: raise("Grok runs do not support Hex bundles")

    bound =
      cond do
        fallback -> fallback["label"]
        local -> local["label"]
        cloud -> cloud["label"]
        true -> "hosted"
      end

    preflight =
      case System.cmd(
             "node",
             [Path.join(@factory_root, "scripts/factory-preflight.mjs"), issue_id] ++ mode_args,
             stderr_to_stdout: true,
             env: [{"FACTORY_MODEL_LABEL", bound}]
           ) do
        {output, 0} -> output
        _ -> raise "Live preflight failed; inspect eligibility and credentials"
      end

    case JSON.decode(preflight) do
      {:ok, %{"issue" => ^expected_issue, "eligible" => true}} -> :ok
      _ -> raise "Live preflight did not verify the selected issue and URL"
    end

    case File.lstat(root) do
      {:error, :enoent} -> :ok
      _ -> raise "Run path already exists; preserve and reconcile it"
    end

    unless File.dir?(Path.dirname(root)), do: raise("Run parent directory does not exist")
    File.mkdir!(root)
    File.chmod!(root, 0o700)
    scratch = Path.join(root, "scratch")
    work = Path.join(root, "work")
    File.mkdir!(work)

    prepared =
      FactoryPrepare.prepare!(repo, base, issue_id, scratch, "git@github.com:#{repo}.git")

    state = %{
      "issue_id" => issue_id,
      "issue_key" => Enum.at(issue, 1),
      "issue_url" => url,
      "repo" => repo,
      "base" => base,
      "base_sha" => prepared.commit,
      "scratch" => scratch,
      "work" => work,
      "workspace" => Path.join(work, Enum.at(issue, 1))
    }

    {model_state, model_env} = model_setup!(root, opts)
    state = Map.merge(state, model_state)
    write_new!(Path.join(root, "run.json"), JSON.encode!(state))
    FactoryRunState.create!(root, state)

    deps = FactoryOps.deps_cache(scratch)
    deps_env = if deps, do: [{~c"FACTORY_EVAL_NODE_MODULES", String.to_charlist(deps)}], else: []

    hex_env =
      model_env ++ deps_env ++ FactoryHexIntake.worker_env!(scratch, root, opts[:hex_project])

    script = Path.join(@factory_root, "scripts/run-symphony-eval.sh")
    ack = "--i-understand-that-this-will-be-running-without-the-usual-guardrails"

    result =
      try do
        supervise!(
          System.find_executable("bash"),
          [script, upstream, scratch, work, issue_id, ack] ++ mode_args,
          timeout * 1000,
          Path.join(root, "controller-output.log"),
          hex_env,
          # Leave the launcher time to wait for the Grok adapter's cleanup.
          if(state["harness"] == "grok", do: 40_000, else: 5_000)
        )
      after
        # Keep staged files while a controller may still be using them.
        if deps && File.lstat(Path.join(work, ".controller-lock")) == {:error, :enoent},
          do: FactoryOps.unstage_deps(state["workspace"])
      end

    unless result == 0,
      do:
        raise(
          "Controller exited with status #{result}; preserve the run and reconcile processes and logs"
        )

    if local, do: FactoryModels.tidy_report(root, state["workspace"])
    {_, report} = validate_run!(root, opts[:queue] == true)

    # Record the attempt only from relay-observed launch evidence.
    # Grok uses a separate launcher with no thread/start confirmation.
    if state["harness"] != "grok" do
      FactoryLaunch.record!(
        root,
        if(report["status"] == "blocked", do: "blocked", else: "finished")
      )
    end

    if opts[:queue] == true and report["status"] == "blocked" do
      claim =
        Path.join([
          System.user_home!(),
          "Library/Application Support/SoftwareFactory/claims",
          issue_id
        ])

      unless File.lstat(claim) == {:error, :enoent},
        do: raise("Blocked worker still has an issue claim; reconcile before continuing")

      {:blocked, state}
    else
      show_review!(root)
      state
    end
  end

  def model_setup!(root, opts) do
    case {opts[:local], opts[:fallback]} do
      {nil, nil} ->
        case opts[:cloud] do
          nil ->
            {%{},
             [
               {~c"FACTORY_MODEL_LABEL", ~c"hosted"},
               {~c"FACTORY_EVAL_LOCAL_MODEL", false},
               {~c"FACTORY_EVAL_GROK", false},
               {~c"FACTORY_EVAL_CODEX_MODEL", false},
               {~c"FACTORY_EVAL_CODEX_EFFORT", false}
             ]}

          cloud ->
            FactoryModels.prepare_cloud!(root, cloud, opts[:timeout])
        end

      {%{} = local, nil} ->
        FactoryModels.prepare!(root, local)

      {%{} = local, %{"label" => bound} = fallback} when is_binary(bound) ->
        {state, env} = FactoryModels.prepare!(root, local, bound)
        {Map.put(state, "fallback", fallback), env}
    end
  end

  # Container dispatch: prepare a workspace directly (no mirror, no
  # Symphony), then run one Codex attempt in an ephemeral container
  # behind the egress proxy and push broker. The worker commits on the
  # issue branch and publishes only through the broker.
  def start_container!(opts) do
    ensure_container_dispatch_safe!()

    %{
      issue_id: issue_id,
      issue_url: url,
      repo: repo,
      base: base,
      root: root,
      timeout: timeout
    } = opts

    issue = if is_binary(url), do: Regex.run(@issue_url, url)

    unless is_binary(issue_id) and Regex.match?(@uuid, issue_id) and not is_nil(issue) and
             is_binary(root) and Path.type(root) == :absolute and is_integer(timeout) and
             timeout in 10..3600,
           do:
             raise(
               "Provide an issue UUID and URL, an absolute new run path, and timeout of 10–3600 seconds"
             )

    if System.get_env("LINEAR_API_KEY") in [nil, ""], do: raise("LINEAR_API_KEY is required")

    case File.lstat(root) do
      {:error, :enoent} -> :ok
      _ -> raise("Run path already exists; preserve and reconcile it")
    end

    unless File.dir?(Path.dirname(root)), do: raise("Run parent directory does not exist")

    File.mkdir!(root)
    File.chmod!(root, 0o700)
    scratch = Path.join(root, "scratch")
    work = Path.join(root, "work")
    File.mkdir!(work)

    prepared =
      FactoryPrepare.prepare!(repo, base, issue_id, scratch, "git@github.com:#{repo}.git")

    workspace = Path.join(work, Enum.at(issue, 1))

    {_, 0} =
      System.cmd("git", ["clone", "--no-local", "--quiet", scratch, workspace],
        stderr_to_stdout: true
      )

    {_, 0} =
      System.cmd(
        "git",
        ["-C", workspace, "checkout", "-q", "-b", "factory-eval/#{issue_id}", prepared.commit],
        stderr_to_stdout: true
      )

    state = %{
      "issue_id" => issue_id,
      "issue_key" => Enum.at(issue, 1),
      "issue_url" => url,
      "repo" => repo,
      "base" => base,
      "base_sha" => prepared.commit,
      "scratch" => scratch,
      "work" => work,
      "workspace" => workspace,
      "container" => true
    }

    write_new!(Path.join(root, "run.json"), JSON.encode!(state))
    FactoryRunState.create!(root, state)

    script = Path.join(@factory_root, "scripts/container_dispatch.sh")

    result =
      supervise!(
        System.find_executable("bash"),
        [
          script,
          root,
          workspace,
          issue_id,
          Enum.at(issue, 1),
          repo,
          base,
          prepared.commit,
          System.get_env("FACTORY_MODEL") || "cloud",
          System.get_env("FACTORY_MTPLX_MODEL") || "",
          System.get_env("FACTORY_OLLAMA_MODEL") || ""
        ],
        timeout * 1000,
        Path.join(root, "controller-output.log")
      )

    unless result == 0,
      do:
        raise(
          "Container dispatch exited with status #{result}; preserve the run and reconcile processes and logs"
        )

    {_, _report} = validate_run!(root)
    show_review!(root)
    state
  end

  defp ensure_container_dispatch_safe! do
    raise "Container dispatch disabled: broker credentials and publication approval are not isolated"
  end

  defp show_review!(root) do
    IO.puts("Worker finished. Austin: review #{Path.join(root, "operator-review.json")}")

    quoted_root = "'" <> String.replace(root, "'", "'\\''") <> "'"

    IO.puts(
      "Run snapshot before committing: elixir scripts/factory_run.exs snapshot --root #{quoted_root}"
    )
  end

  def validate_run!(root, allow_blocked \\ false) do
    state = state!(root)
    reject_unquarantined_container!(state)

    if File.exists?(Path.join(root, "continuation.json")),
      do: raise("Continuation requires operator reconciliation before delivery gates")

    case File.lstat(Path.join(state["work"], ".controller-lock")) do
      {:error, :enoent} -> :ok
      _ -> raise "Controller lock exists; reconcile processes before continuing"
    end

    outcome = read_object!(Path.join(state["work"], ".factory-outcome.json"), 2048)

    unless outcome["issue_id"] == state["issue_id"] and outcome["outcome"] == "finished",
      do: raise("Worker outcome is missing, blocked, or failed; inspect the preserved run")

    FactoryOps.grok_finished!(root, state, outcome)

    report = preserve_report!(root, state)
    encoded = JSON.encode!(report)
    review!(root)

    if report["status"] == "blocked" and not allow_blocked do
      unless File.regular?(Path.join(root, "resolution.json")),
        do: raise("Worker requested input; inspect the preserved report")

      resolution = read_object!(Path.join(root, "resolution.json"), 8192)

      unless resolution["report_sha256"] == hash(encoded) and
               is_binary(resolution["snapshot_sha256"]) and
               is_binary(resolution["evidence"]) and resolution["evidence"] != "",
             do: raise("Worker resolution does not match the preserved report")
    end

    {state, report}
  end

  # A repair worker's report, checked like the original one.
  def repair_report!(workspace, issue),
    do: checked_report!(Path.join(workspace, ".factory-worker-report.json"), issue)

  defp checked_report!(report_path, issue) do
    report = read_object!(report_path, 16_384)
    validate_worker_report!(report, issue)
    report
  end

  defp preserve_report!(root, state) do
    report =
      checked_report!(
        Path.join(state["workspace"], ".factory-worker-report.json"),
        state["issue_key"]
      )

    target = Path.join(root, "report.json")
    encoded = JSON.encode!(report)

    case File.lstat(target) do
      {:error, :enoent} ->
        write_new!(target, encoded)

      {:ok, %{type: :regular}} ->
        unless File.read!(target) == encoded,
          do: raise("Saved report differs; reconcile before continuing")

      _ ->
        raise("Unsafe saved report")
    end

    report
  end

  def validate_worker_report!(report, issue) do
    required = ~w(issue status summary tests improvement)

    unless is_map(report) and is_binary(issue) and
             Enum.sort(Map.keys(report)) == Enum.sort(required) and
             report["issue"] == issue and
             report["status"] in ["ready", "blocked"] and
             Enum.all?(required, fn key ->
               value = report[key]

               is_binary(value) and byte_size(value) in 1..3000 and
                 not Regex.match?(@sensitive, value) and
                 not Regex.match?(~r/[\x00-\x1f\x7f]/, value)
             end),
           do:
             raise(
               "Worker report is malformed or contains sensitive-looking text; review it locally"
             )

    report
  end

  # Review collects data only: it never resolves, retries, or publishes a run.
  def review!(root) do
    state = state!(root)

    case File.lstat(Path.join(state["work"], ".controller-lock")) do
      {:error, :enoent} -> :ok
      _ -> raise "Controller lock exists; reconcile processes before continuing"
    end

    FactoryOps.grok_gate!(root, state)
    report = preserve_report!(root, state)
    path = Path.join(state["workspace"], ".factory-worker-proposals.json")

    proposals =
      case File.lstat(path) do
        {:error, :enoent} ->
          []

        _ ->
          object = read_object!(path, 16_384)
          entries = object["proposals"]

          unless Enum.sort(Map.keys(object)) == ~w(issue proposals) and
                   object["issue"] == state["issue_key"] and is_list(entries) and
                   length(entries) <= 10 and Enum.all?(entries, &valid_proposal?/1),
                 do: raise("Worker proposals are malformed or sensitive-looking; review locally")

          entries
      end

    review = %{
      "issue" => state["issue_key"],
      "issue_id" => state["issue_id"],
      "run" => hash(Path.expand(root)),
      "report_sha256" => hash(JSON.encode!(report)),
      "report" => report,
      "proposals" => proposals,
      "worker_outcome" => review_outcome!(state["work"]),
      "access_request" => WorkerAccess.intake!(state["workspace"], hash(Path.expand(root))),
      "classification" => if(proposals == [], do: "not supplied", else: "worker supplied"),
      "authority" => "Non-executable; Austin reviews evidence and decides any separate action"
    }

    target = Path.join(root, "operator-review.json")
    encoded = JSON.encode!(review)

    case File.lstat(target) do
      {:error, :enoent} ->
        write_new!(target, encoded)
        review

      {:ok, %{type: :regular}} ->
        saved = File.read!(target)
        legacy = Map.delete(review, "worker_outcome")
        older = Map.delete(legacy, "access_request")

        cond do
          saved == encoded -> review
          saved == JSON.encode!(legacy) -> legacy
          is_nil(review["access_request"]) and saved == JSON.encode!(older) -> older
          true -> raise "Saved review differs; reconcile before continuing"
        end

      _ ->
        raise("Unsafe operator review record")
    end
  end

  defp review_outcome!(work) do
    path = Path.join(work, ".factory-outcome.json")

    case File.lstat(path) do
      {:error, :enoent} -> nil
      _ -> read_object!(path, 2048)
    end
  end

  # Invoke from an operator-owned IEx process after inspecting the exact review.
  def access_session!(root) do
    review = review!(root)
    WorkerAccess.start_link(root, review["access_request"])
  end

  def stopped_worker!(root) do
    WorkerContinuation.binding!(root, review!(root), state!(root))
  end

  # Separate opt-in: legacy read-only sessions cannot launch a worker.
  def continuation_session!(root) do
    review = review!(root)
    binding = WorkerContinuation.binding!(root, review, state!(root))

    case WorkerAccess.start_link(root, review["access_request"], binding) do
      {:ok, pid} -> {:ok, pid, binding}
      error -> error
    end
  end

  # A local writer has its own one-use authorization. A base read grants no write capability.
  def continuation_session!(%{"request" => nil} = binding, :local, approval) do
    root = binding["root"]
    path = Path.join(root, "local-decision.json")
    decision = read_object!(path, 4096)

    unless WorkerContinuation.unchanged_under_lock?(binding) and
             File.lstat(Path.join(root, "access-session.jsonl")) == {:error, :enoent} and
             decision["operation"] == "local.workspace-write" and decision["verdict"] == "approve" and
             decision["expires"] > System.system_time(:second) and is_integer(decision["expires"]) and
             decision["digest"] == approval and decision["session"] == binding["session"],
           do: raise("Local workspace write denied or expired")

    unless Regex.match?(~r/\A[a-f0-9]{64}\z/, approval), do: raise("Invalid grant")
    # This receipt stays with the run even when an operator archives attempt records.
    write_new!(Path.join(root, "spent-" <> approval), JSON.encode!(decision))
    write_new!(Path.join(root, "local-consumed.json"), JSON.encode!(decision))
    :ok
  end

  defp valid_proposal?(entry) when is_map(entry) do
    Enum.sort(Map.keys(entry)) == ~w(category evidence impact observation remedy) and
      entry["category"] in ~w(quality_failure access_request improvement_suggestion) and
      Enum.all?(Map.values(entry), fn value ->
        is_binary(value) and byte_size(value) in 1..1000 and
          not Regex.match?(@sensitive, value) and
          not Regex.match?(~r/[\x00-\x1f\x7f]/, value)
      end)
  end

  defp valid_proposal?(_), do: false

  defp preview_diff!(state) do
    if state["container"] do
      FactoryCommit.preview_container!(state["workspace"], state["issue_id"], state["base_sha"])
    else
      FactoryCommit.preview!(
        state["workspace"],
        state["issue_id"],
        state["base_sha"]
      )
    end
  end

  def snapshot!(root) do
    {state, report} = validate_run!(root)

    diff = preview_diff!(state)

    if diff == "", do: raise("Worker produced no reviewable changes")
    FactoryOps.grok_screen_text!(root, state, diff)
    digest = FactoryCommit.digest(diff)

    if report["status"] == "blocked" do
      resolution = read_object!(Path.join(root, "resolution.json"), 8192)

      unless resolution["snapshot_sha256"] == digest,
        do: raise("Resolved snapshot changed; reconcile the run")
    end

    {diff, digest}
  end

  def resolve!(root, evidence) do
    {state, report} = validate_run!(root, true)
    unless report["status"] == "blocked", do: raise("Worker did not report a blocker")

    unless is_binary(evidence) and byte_size(evidence) in 1..3000 and
             not Regex.match?(@sensitive, evidence),
           do: raise("Provide reviewed resolution evidence without sensitive-looking text")

    path = Path.join(root, "resolution.json")
    if File.exists?(path), do: raise("Resolution record exists; reconcile before retrying")

    FactoryOps.with_deps(FactoryOps.deps_cache(state["scratch"]), state["workspace"], fn ->
      FactoryCommit.qa!(state["workspace"])
    end)

    diff = preview_diff!(state)

    if diff == "", do: raise("Worker produced no reviewable changes")
    FactoryOps.grok_screen_text!(root, state, diff)

    resolution = %{
      "report_sha256" => hash(JSON.encode!(report)),
      "snapshot_sha256" => FactoryCommit.digest(diff),
      "evidence" => evidence
    }

    write_new!(path, JSON.encode!(resolution))
    resolution
  end

  def commit!(root, digest, message) do
    {state, _} = validate_run!(root)
    record = Path.join(root, "commit.json")
    if File.exists?(record), do: raise("Commit record exists; reconcile before retrying")
    {_, current_digest} = snapshot!(root)

    unless current_digest == digest,
      do: raise("Commit requires the reviewed hash of the current snapshot")

    commit =
      if state["container"] do
        FactoryCommit.commit_container!(
          state["workspace"],
          state["issue_id"],
          state["base_sha"],
          digest
        )
      else
        FactoryOps.with_deps(FactoryOps.deps_cache(state["scratch"]), state["workspace"], fn ->
          FactoryCommit.commit!(
            state["workspace"],
            state["issue_id"],
            state["base_sha"],
            digest,
            message
          )
        end)
      end

    write_new!(record, JSON.encode!(%{"commit" => commit, "snapshot_sha256" => digest}))
    commit
  end

  def commit_unattended!(root, digest, message) do
    {state, report} = validate_run!(root)
    record = Path.join(root, "commit.json")
    if File.exists?(record), do: raise("Commit record exists; reconcile before retrying")
    unless report["status"] == "ready", do: raise("Only a ready worker report can be committed")

    commit =
      FactoryCommit.commit_unattended!(
        state["workspace"],
        state["issue_id"],
        state["base_sha"],
        digest,
        message
      )

    write_new!(record, JSON.encode!(%{"commit" => commit, "snapshot_sha256" => digest}))
    commit
  end

  # --- Automatic repair series (ADR 0010) ---

  # Repair commits recorded after the original one, oldest first.
  def repairs!(root) do
    path = Path.join(root, "repairs.json")

    case File.lstat(path) do
      {:error, :enoent} ->
        []

      _ ->
        case read_object!(path, 2048) do
          %{"commits" => [_ | _] = commits} -> commits
          _ -> raise "Invalid repair record"
        end
    end
  end

  def tip!(root),
    do: List.last(repairs!(root)) || read_object!(Path.join(root, "commit.json"), 2048)["commit"]

  def commit_repair!(root, from, digest, message) do
    {state, _} = validate_run!(root)
    unless tip!(root) == from, do: raise("The repair does not start at the latest commit")
    earlier = repairs!(root)
    if length(earlier) >= 2, do: raise("This run has no repair rounds left")

    commit =
      FactoryCommit.commit_unattended!(
        state["workspace"],
        state["issue_id"],
        from,
        digest,
        message
      )

    FactoryOps.write!(Path.join(root, "repairs.json"), %{"commits" => earlier ++ [commit]})
    commit
  end

  # Returns :synced only when Linear confirmed In Review.
  def deliver_review!(root, plan, approval) do
    state = state!(root)
    reject_unquarantined_container!(state)

    unless plan.repo == "sondy91/software-factory" and plan.base == "main",
      do: raise("Linear review synchronization is scoped to Software Factory main")

    case preflight(state, root, plan, "--review-check") do
      {_, 0} -> :ok
      {message, _} -> raise "Independent review check failed: #{String.trim(message)}"
    end

    case FactoryPublish.promote!(plan, approval) do
      {:ok, _url} -> :ok
      _ -> raise "The PR was not promoted"
    end

    case preflight(state, root, plan, "--review") do
      {"In Review" <> _, 0} -> :synced
      {message, _} -> raise "Linear review sync failed: #{String.trim(message)}"
    end
  end

  # Remember the reviewed evidence and its approval hash beside the run.
  def save_publication!(root, evidence) do
    {plan, digest} = publication!(root, evidence)

    FactoryOps.write!(Path.join(root, "publication.json"), %{
      "evidence" => evidence || saved_publication(root)["evidence"],
      "approval" => digest,
      "commit" => plan.commit
    })

    {plan, digest}
  end

  def saved_publication(root) when is_binary(root),
    do: FactoryOps.read(Path.join(root, "publication.json")) || %{}

  def saved_publication(_), do: %{}

  def publication!(root, evidence) do
    {state, _} = validate_run!(root)
    record = read_object!(Path.join(root, "commit.json"), 2048)
    evidence = evidence || saved_publication(root)["evidence"]

    if not is_binary(evidence) or evidence == "" or Regex.match?(@sensitive, evidence),
      do: raise("Provide reviewed evidence without sensitive-looking text")

    opts = %{
      workspace: state["workspace"],
      issue_id: state["issue_id"],
      issue_url: state["issue_url"],
      repo: state["repo"],
      base: state["base"],
      base_sha: state["base_sha"],
      commit: record["commit"],
      evidence: evidence
    }

    case repairs!(root) do
      [] ->
        FactoryPublish.prepare!(opts)

      repairs ->
        series = [record["commit"] | repairs]

        FactoryPublish.prepare!(
          Map.merge(opts, %{commit: List.last(series), earlier: Enum.drop(series, -1)})
        )
    end
  end

  def sync_review!(
        root,
        plan,
        remaining_checks \\ 0,
        approval \\ nil,
        promote \\ &FactoryPublish.promote!/2
      ) do
    state = state!(root)
    reject_unquarantined_container!(state)

    unless plan.repo == "sondy91/software-factory" and plan.base == "main",
      do: raise("Linear review synchronization is scoped to Software Factory main")

    # Independent review gates promotion: a green draft without a pass
    # stays a draft and Linear stays In Progress.
    {approval, remaining_checks} =
      case preflight(state, root, plan, "--review-check") do
        {_, 0} ->
          {approval, remaining_checks}

        {message, _} ->
          IO.puts(
            "Linear review sync is pending independent review: #{String.trim(message)} Retry with sync-review using the same run, evidence and --approve hash."
          )

          {nil, 0}
      end

    case promote.(plan, approval) do
      {:ok, url} ->
        case preflight(state, root, plan, "--review") do
          {"In Review" <> _, 0} ->
            IO.puts("Linear In Review: #{url}")

          {message, _} ->
            raise "Draft PR exists, but Linear review sync failed: #{String.trim(message)}"
        end

      :pending when remaining_checks > 0 ->
        Process.sleep(10_000)
        sync_review!(root, plan, remaining_checks - 1, approval, promote)

      :pending ->
        IO.puts(
          "Linear review sync is pending promotion approval or passing CI. Retry with sync-review using the same run, evidence and --approve hash."
        )
    end
  end

  defp preflight(state, root, plan, mode) do
    System.cmd(
      "node",
      [
        Path.join(__DIR__, "factory-preflight.mjs"),
        mode,
        state["issue_id"],
        state["issue_key"],
        root,
        plan.base_sha,
        plan.commit
      ],
      stderr_to_stdout: true
    )
  end

  def supervise!(executable, args, timeout_ms, log_path \\ nil, env \\ [], grace \\ 5_000)
      when is_binary(executable) and is_list(args) and timeout_ms > 0 do
    log =
      case log_path do
        nil -> nil
        :stdio -> :stdio
        path -> File.open!(path, [:write, :exclusive, :binary])
      end

    if is_binary(log_path), do: File.chmod!(log_path, 0o600)

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: args,
        env: [{~c"FACTORY_EVAL_AUTOSTOP", ~c"1"} | env]
      ])

    pid =
      case Port.info(port, :os_pid) do
        {:os_pid, pid} -> pid
        nil -> nil
      end

    try do
      Process.put({__MODULE__, :grace}, grace)
      wait!(port, pid, System.monotonic_time(:millisecond) + timeout_ms, log)
    after
      Process.delete({__MODULE__, :grace})
      if is_binary(log_path), do: File.close(log)
    end
  end

  defp wait!(port, pid, deadline, log) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining <= 0 do
      if pid, do: System.cmd("kill", ["-TERM", Integer.to_string(pid)], stderr_to_stdout: true)

      receive do
        {^port, {:exit_status, _}} -> :ok
      after
        Process.get({__MODULE__, :grace}, 5_000) -> :ok
      end

      raise "Run deadline exceeded; reconcile controller and worker processes before retrying"
    end

    receive do
      {^port, {:data, data}} ->
        if log, do: IO.binwrite(log, data)
        wait!(port, pid, deadline, log)

      {^port, {:exit_status, status}} ->
        status
    after
      min(remaining, 1_000) -> wait!(port, pid, deadline, log)
    end
  end

  defp reject_unquarantined_container!(state) do
    if state["container"],
      do: raise("Container adoption disabled: worker Git metadata and tests require quarantine")

    if Map.has_key?(state, "mirror"),
      do: raise("Mirror adoption retired: worker-controlled Git metadata is not trusted")
  end

  defp state!(root) do
    unless is_binary(root) and Path.type(root) == :absolute,
      do: raise("Provide an absolute run root")

    state = read_object!(Path.join(root, "run.json"), 8192)
    keys = ~w(issue_id issue_key issue_url repo base base_sha scratch work workspace)

    unless Enum.all?(keys, &(is_binary(state[&1]) and state[&1] != "")),
      do: raise("Run record is incomplete")

    unless Regex.match?(@uuid, state["issue_id"]) and
             Regex.match?(~r/\AAS-[0-9]+\z/, state["issue_key"]),
           do: raise("Run issue identity is invalid")

    unless state["scratch"] == Path.join(root, "scratch") and
             state["work"] == Path.join(root, "work") and
             state["workspace"] == Path.join(state["work"], state["issue_key"]),
           do: raise("Run paths do not match the recorded root")

    state
  end

  defp read_object!(path, max) do
    case File.lstat(path) do
      {:ok, %{type: :regular, size: size}} when size > 0 and size <= max ->
        case JSON.decode(File.read!(path)) do
          {:ok, object} when is_map(object) -> object
          _ -> raise "Invalid JSON record: #{Path.basename(path)}"
        end

      _ ->
        raise "Missing, unsafe, or oversized record: #{Path.basename(path)}"
    end
  end

  defp write_new!(path, contents) do
    File.write!(path, contents, [:write, :exclusive])
    File.chmod!(path, 0o600)
  end

  defp hash(value), do: :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)
end

if System.get_env("FACTORY_RUN_TEST") != "1" do
  {options, args, invalid} =
    OptionParser.parse(System.argv(),
      strict: [
        repo: :string,
        base: :string,
        issue_id: :string,
        issue_url: :string,
        upstream: :string,
        root: :string,
        timeout: :integer,
        hex_project: :string,
        snapshot_sha: :string,
        message: :string,
        evidence: :string,
        approve: :string
      ]
    )

  try do
    if invalid != [], do: raise("Unexpected options")

    case args do
      ["start"] ->
        FactoryRun.start!(%{
          issue_id: options[:issue_id],
          issue_url: options[:issue_url],
          repo: options[:repo],
          base: options[:base] || "main",
          upstream: options[:upstream],
          root: options[:root],
          hex_project: options[:hex_project],
          timeout: options[:timeout] || 900
        })

      ["review"] ->
        FactoryRun.review!(options[:root])

        IO.puts(
          "Austin: review #{Path.join(options[:root], "operator-review.json")}; proposals authorize no actions"
        )

      ["snapshot"] ->
        {diff, digest} = FactoryRun.snapshot!(options[:root])
        IO.write(diff)
        IO.puts("\nSnapshot SHA-256: #{digest}")

      ["resolve"] ->
        FactoryRun.resolve!(options[:root], options[:evidence])
        IO.puts("Blocker resolution recorded; review the snapshot before committing")

      ["commit"] ->
        IO.puts(
          "Operator-created commit: #{FactoryRun.commit!(options[:root], options[:snapshot_sha], options[:message])}"
        )

      ["plan"] ->
        {plan, digest} = FactoryRun.save_publication!(options[:root], options[:evidence])

        IO.puts(
          "Repository: #{plan.repo}\nBranch: #{plan.branch}\nBase: #{plan.base} #{plan.base_sha}\nCommit: #{plan.commit}\nTitle: #{plan.title}\n\n#{plan.body}\nApproval SHA-256: #{digest}"
        )

      ["publish"] ->
        {plan, _} = FactoryRun.publication!(options[:root], options[:evidence])
        IO.puts("Draft PR: #{FactoryPublish.publish!(plan, options[:approve])}")

        if plan.repo == "sondy91/software-factory" and plan.base == "main",
          do: FactoryRun.sync_review!(options[:root], plan, 0, options[:approve])

      ["container"] ->
        FactoryRun.start_container!(%{
          issue_id: options[:issue_id],
          issue_url: options[:issue_url],
          repo: options[:repo],
          base: options[:base] || "main",
          root: options[:root],
          timeout: options[:timeout] || 900
        })

      ["sync-review"] ->
        {plan, _} = FactoryRun.publication!(options[:root], options[:evidence])

        approval =
          options[:approve] ||
            if(is_nil(options[:evidence]),
              do: FactoryRun.saved_publication(options[:root])["approval"]
            )

        FactoryRun.sync_review!(options[:root], plan, 0, approval)

      _ ->
        raise "Use start, container, review, resolve, snapshot, commit, plan, publish, or sync-review"
    end
  rescue
    e ->
      IO.puts(:stderr, Exception.message(e))
      System.halt(1)
  end
end
