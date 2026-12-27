unless Code.ensure_loaded?(WorkerAccess), do: Code.require_file("worker_access.exs", __DIR__)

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
  @sensitive ~r/(?:lin_api_|gh[pousr]_|github_pat_|sk-[A-Za-z0-9]|bearer\s+|-----BEGIN |[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})/i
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

    preflight =
      case System.cmd(
             "node",
             [Path.join(@factory_root, "scripts/factory-preflight.mjs"), issue_id] ++ mode_args,
             stderr_to_stdout: true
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

    # Atomic checkpoint mirror: the sandbox protects the workspace .git,
    # so the worker commits into this clone and the controller adopts it.
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-" <> (:crypto.hash(:sha256, root) |> Base.encode16(case: :lower))
      )

    unless File.lstat(mirror) == {:error, :enoent},
      do: raise("Mirror path already exists; preserve and reconcile it")

    System.cmd(
      "git",
      [
        "clone",
        "--no-local",
        "--quiet",
        "--",
        scratch,
        mirror
      ],
      stderr_to_stdout: true
    )
    |> case do
      {_, 0} -> :ok
      _ -> raise("Mirror clone failed; reconcile the run")
    end

    System.cmd(
      "git",
      ["-C", mirror, "checkout", "--quiet", "-B", "factory-eval/#{issue_id}", prepared.commit],
      stderr_to_stdout: true
    )
    |> case do
      {_, 0} -> :ok
      _ -> raise("Mirror branch creation failed; reconcile the run")
    end

    File.chmod!(mirror, 0o700)
    File.chmod!(Path.join(mirror, ".git"), 0o700)

    for [key, value] <- [["user.name", "Factory Worker"], ["user.email", "factory@localhost"]] do
      case System.cmd("git", ["-C", mirror, "config", key, value], stderr_to_stdout: true) do
        {_, 0} -> :ok
        _ -> raise("Mirror identity configuration failed; reconcile the run")
      end
    end

    state = %{
      "issue_id" => issue_id,
      "issue_key" => Enum.at(issue, 1),
      "issue_url" => url,
      "repo" => repo,
      "base" => base,
      "base_sha" => prepared.commit,
      "scratch" => scratch,
      "work" => work,
      "workspace" => Path.join(work, Enum.at(issue, 1)),
      "mirror" => mirror
    }

    write_new!(Path.join(root, "run.json"), JSON.encode!(state))

    hex_env =
      [
        {~c"FACTORY_EVAL_MIRROR", String.to_charlist(mirror)}
        | FactoryHexIntake.worker_env!(scratch, root, opts[:hex_project])
      ]

    script = Path.join(@factory_root, "scripts/run-symphony-eval.sh")
    ack = "--i-understand-that-this-will-be-running-without-the-usual-guardrails"

    result =
      supervise!(
        System.find_executable("bash"),
        [script, upstream, scratch, work, issue_id, ack] ++ mode_args,
        timeout * 1000,
        Path.join(root, "controller-output.log"),
        hex_env
      )

    unless result == 0,
      do:
        raise(
          "Controller exited with status #{result}; preserve the run and reconcile processes and logs"
        )

    {_, report} = validate_run!(root, opts[:queue] == true)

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

  defp preserve_report!(root, state) do
    report_path = Path.join(state["workspace"], ".factory-worker-report.json")
    report = read_object!(report_path, 16_384)
    validate_worker_report!(report, state["issue_key"])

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
        state["base_sha"],
        state["mirror"]
      )
    end
  end

  def snapshot!(root) do
    {state, report} = validate_run!(root)

    diff = preview_diff!(state)

    if diff == "", do: raise("Worker produced no reviewable changes")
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

    {_, status} =
      System.cmd("npm", ["run", "qa"],
        cd: state["workspace"],
        into: IO.stream(:stdio, :line),
        stderr_to_stdout: true
      )

    unless status == 0, do: raise("Operator quality checks failed; blocker remains")

    diff = preview_diff!(state)

    if diff == "", do: raise("Worker produced no reviewable changes")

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
        FactoryCommit.commit!(
          state["workspace"],
          state["issue_id"],
          state["base_sha"],
          digest,
          message,
          state["mirror"]
        )
      end

    write_new!(record, JSON.encode!(%{"commit" => commit, "snapshot_sha256" => digest}))
    commit
  end

  def publication!(root, evidence) do
    {state, _} = validate_run!(root)
    record = read_object!(Path.join(root, "commit.json"), 2048)

    if not is_binary(evidence) or evidence == "" or Regex.match?(@sensitive, evidence),
      do: raise("Provide reviewed evidence without sensitive-looking text")

    FactoryPublish.prepare!(%{
      workspace: state["workspace"],
      issue_id: state["issue_id"],
      issue_url: state["issue_url"],
      repo: state["repo"],
      base: state["base"],
      base_sha: state["base_sha"],
      commit: record["commit"],
      evidence: evidence
    })
  end

  def sync_review!(root, plan, remaining_checks \\ 0, approval \\ nil) do
    state = state!(root)
    reject_unquarantined_container!(state)

    unless plan.repo == "sondy91/software-factory" and plan.base == "main",
      do: raise("Linear review synchronization is scoped to Software Factory main")

    # Independent review gates promotion: a green draft without a pass
    # stays a draft and Linear stays In Progress.
    case preflight(state, root, plan, "--review-check") do
      {_, 0} ->
        :ok

      {message, _} ->
        IO.puts(
          "Linear review sync is pending independent review: #{String.trim(message)} Retry with sync-review using the same run, evidence and --approve hash."
        )
    end

    case FactoryPublish.promote!(plan, approval) do
      {:ok, url} ->
        case preflight(state, root, plan, "--review") do
          {"In Review" <> _, 0} ->
            IO.puts("Linear In Review: #{url}")

          {message, _} ->
            raise "Draft PR exists, but Linear review sync failed: #{String.trim(message)}"
        end

      :pending when remaining_checks > 0 ->
        Process.sleep(10_000)
        sync_review!(root, plan, remaining_checks - 1, approval)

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

  def supervise!(executable, args, timeout_ms, log_path \\ nil, env \\ [])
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
      wait!(port, pid, System.monotonic_time(:millisecond) + timeout_ms, log)
    after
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
        5_000 -> :ok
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
        {plan, digest} = FactoryRun.publication!(options[:root], options[:evidence])

        IO.puts(
          "Repository: #{plan.repo}\nBranch: #{plan.branch}\nBase: #{plan.base} #{plan.base_sha}\nCommit: #{plan.commit}\nTitle: #{plan.title}\n\n#{plan.body}\nApproval SHA-256: #{digest}"
        )

      ["publish"] ->
        {plan, _} = FactoryRun.publication!(options[:root], options[:evidence])
        IO.puts("Draft PR: #{FactoryPublish.publish!(plan, options[:approve])}")

        if plan.repo == "sondy91/software-factory" and plan.base == "main",
          do: FactoryRun.sync_review!(options[:root], plan, 24, options[:approve])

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
        FactoryRun.sync_review!(options[:root], plan, 0, options[:approve])

      _ ->
        raise "Use start, container, review, resolve, snapshot, commit, plan, publish, or sync-review"
    end
  rescue
    e ->
      IO.puts(:stderr, Exception.message(e))
      System.halt(1)
  end
end
