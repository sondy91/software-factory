System.put_env("FACTORY_RUN_TEST", "1")
unless Code.ensure_loaded?(FactoryRun), do: Code.require_file("factory_run.exs", __DIR__)

defmodule LocalHandoff do
  @fields ~w(task changes tests remaining next)

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir)
    String.trim_trailing(out)
  end

  defp registry,
    do: Path.join(System.fetch_env!("HOME"), "Library/Application Support/SoftwareFactory")

  defp inside?(dir, parent) do
    {parent, 0} = System.cmd("realpath", [parent])
    {dir, 0} = System.cmd("realpath", [dir])
    parent = String.trim_trailing(parent)
    dir = String.trim_trailing(dir)
    dir == parent or String.starts_with?(dir, parent <> "/")
  end

  defp manual!(dir) do
    if File.lstat(Path.join(Path.dirname(dir), ".controller-lock")) != {:error, :enoent},
      do: raise("Hosted controller owns this work root")

    branch = git(dir, ~w(symbolic-ref --short HEAD))

    if String.starts_with?(branch, "factory-eval/") or
         (File.dir?(registry()) and inside?(dir, registry())) or
         File.exists?(Path.expand("../../run.json", dir)) or
         File.exists?(Path.join(dir, ".factory-worker-report.json")),
       do: raise("Use the factory run root for claimed work")

    for file <- Path.wildcard(registry() <> "/claims/*/work-root") do
      if inside?(dir, String.trim(File.read!(file))),
        do: raise("Claimed workspace")
    end

    for file <- Path.wildcard(registry() <> "/queue/dispatches/*/intent.json") do
      run = JSON.decode!(File.read!(file))["run"]
      if inside?(dir, run), do: raise("Dispatched workspace")
    end
  end

  defp context("manual") do
    dir = git(".", ~w(rev-parse --show-toplevel))

    manual!(dir)
    meta = git(dir, ~w(rev-parse --absolute-git-dir))

    if File.lstat(Path.join(meta, "local-session.json")) != {:error, :enoent},
      do: raise("Reconcile prior manual session")

    {meta, dir, nil}
  end

  defp context(root) do
    b = FactoryRun.stopped_worker!(root)

    if File.lstat(Path.join(root, "continuation.json")) != {:error, :enoent},
      do: raise("Reconcile existing continuation")

    {root, b["workspace"], b}
  end

  defp identity(dir, b) do
    %{
      "workspace" => checked!(dir),
      "branch" => checked!(git(dir, ~w(symbolic-ref --short HEAD))),
      "head" => git(dir, ~w(rev-parse HEAD)),
      "issue" => b["issue"],
      "run" => b["run"],
      "session" => b["session"],
      "issue_id" => b["issue_id"]
    }
  end

  # Checkpoint text is forwarded to the model. Keep authentication arguments
  # out of summaries even when values are too short for token detection.
  @http_client ~r/\b(?:curl|wget)(?:\.exe)?\b/i
  @auth_option ~r/(?:^|[\s"'=])(?:--(?:user|proxy-user|http-user|oauth2-bearer|cookie|header|netrc-file)(?:[\s="']|$)|-[a-zA-Z]*[uUbH])/

  defp checked!(value) do
    unless is_binary(value) and byte_size(value) in 1..500 and String.trim(value) != "" and
             not (Regex.match?(@http_client, value) and Regex.match?(@auth_option, value)) and
             not Regex.match?(
               ~r/[\x00-\x1f\x7f]|(?:basic|bearer)\s+|(?:authorization|(?:set-)?cookie|user|assistant|developer|system|transcript)\s*:|password|secret|token\s*[:=]|api[_-]?key|xox[baprs]-|["']role["']\s*:\s*["'](?:assistant|user|system|developer|tool)["']|gh[pousr]_|github_pat_|lin_api_|\bsk-|-----BEGIN|:\/\/|[\w-]{40,}/i,
               value
             ),
           do: raise("Use short plain summaries without credentials or logs")

    value
  end

  def save(target, notes) do
    {root, dir, b} = context(target)
    data = Map.new(@fields, fn key -> {key, checked!(notes[key])} end)
    path = Path.join(root, "local-handoff.json")

    bytes =
      JSON.encode!(
        Map.put(
          Map.merge(identity(dir, b), data),
          "attempt",
          Base.encode16(:crypto.strong_rand_bytes(16))
        )
      )

    tmp = path <> "." <> Base.encode16(:crypto.strong_rand_bytes(12))

    try do
      File.open!(tmp, [:write, :exclusive], fn f ->
        File.chmod!(tmp, 0o600)
        :ok = IO.binwrite(f, bytes)
        :ok = :file.sync(f)
      end)

      File.ln!(tmp, path)
    after
      File.rm(tmp)
    end

    IO.puts(path)
  end

  @model_id ~r|\A[a-zA-Z0-9][a-zA-Z0-9._:-]*(?:/[a-zA-Z0-9][a-zA-Z0-9._:-]*)?\z|
  defp mtplx_models! do
    with {body, 0} <-
           System.cmd("curl", ~w(-q -fs --noproxy * --max-time 3 http://127.0.0.1:8000/v1/models)),
         {:ok, %{"data" => models}} when is_list(models) <- JSON.decode(body) do
      valid =
        Enum.filter(models, fn
          %{"owned_by" => "mtplx", "id" => id} when is_binary(id) ->
            Regex.match?(@model_id, id)

          _ ->
            false
        end)

      # MTPLX 3 single-model servers omit loaded. Require a healthy matching
      # model in that case, never override a negative or ambiguous listing.
      case valid do
        [%{"id" => id} = only] when not is_map_key(only, "loaded") and length(models) == 1 ->
          [%{"loaded" => healthy_model?(id), "id" => id, "owned_by" => "mtplx"}]

        _ ->
          valid
      end
    else
      _ -> raise "Check MTPLX on loopback port 8000. Checkpoint retained."
    end
  end

  defp healthy_model?(id) do
    with {body, 0} <-
           System.cmd("curl", ~w(-q -fs --noproxy * --max-time 3 http://127.0.0.1:8000/health)),
         {:ok, %{"ok" => true, "model" => ^id} = health} <- JSON.decode(body) do
      Map.get(health, "loaded", true) == true
    else
      _ -> false
    end
  end

  defp ollama_loaded_ids! do
    with {body, 0} <-
           System.cmd("curl", ~w(-q -fs --noproxy * --max-time 3 http://127.0.0.1:11434/api/ps)),
         {:ok, %{"models" => models}} when is_list(models) <- JSON.decode(body) do
      models
      |> Enum.map(& &1["name"])
      |> Enum.filter(&is_binary/1)
      |> Enum.filter(&Regex.match?(@model_id, &1))
    else
      _ -> raise "Check Ollama on loopback port 11434. Checkpoint retained."
    end
  end

  defp safely_loaded(fun) do
    try do
      fun.()
    rescue
      _ -> []
    end
  end

  def select_model!([model]), do: model

  def select_model!([]) do
    case safely_loaded(fn -> Enum.filter(mtplx_models!(), &(&1["loaded"] == true)) end) do
      [%{"id" => id}] ->
        "mtplx/" <> id

      _ ->
        case safely_loaded(&ollama_loaded_ids!/0) do
          [model] ->
            "ollama/" <> model

          _ ->
            raise "Select one local model explicitly with mtplx/<model-id> or ollama/<model-id>. Checkpoint retained."
        end
    end
  end

  def preflight!("mtplx/" <> model) do
    unless Regex.match?(@model_id, model),
      do: raise("Specify mtplx/ followed by a local model ID")

    case Enum.filter(mtplx_models!(), &(&1["id"] == model)) do
      [%{"loaded" => true}] ->
        :ok

      _ ->
        raise "Check MTPLX on loopback port 8000 and load the selected model. Checkpoint retained."
    end
  end

  def preflight!("ollama/" <> model) do
    unless Regex.match?(@model_id, model),
      do: raise("Specify ollama/ followed by a local model ID")

    if model in ollama_loaded_ids!() do
      :ok
    else
      raise "Check Ollama on loopback port 11434 and load the selected model. Checkpoint retained."
    end
  end

  def preflight!(_model),
    do: raise("Only mtplx/ and ollama/ models are supported. Checkpoint retained.")

  defp dispatch!(b) do
    id = b["issue_id"]
    dispatch = Path.join([registry(), "queue", "dispatches", id])
    intent = JSON.decode!(File.read!(Path.join(dispatch, "intent.json")))
    outcome = JSON.decode!(File.read!(Path.join(dispatch, "outcome.json")))

    unless intent["run"] == b["root"] and intent["issue_id"] == id and
             intent["issue"] == b["issue"] and
             outcome["status"] == "blocked" and
             git(b["workspace"], ~w(symbolic-ref --short HEAD)) == "factory-eval/" <> id and
             Enum.all?(
               ~w(commit.json resolution.json access-session.jsonl),
               &(File.lstat(Path.join(b["root"], &1)) == {:error, :enoent})
             ),
           do: raise("Reconcile dispatch or delivery state")

    if b["request"] != nil, do: raise("Use the scoped access decision workflow first")
  end

  defp claim!(b, action) do
    script = Path.join(__DIR__, "factory_claim.sh")
    args = [Path.join(registry(), "claims"), b["issue_id"], b["work"], System.pid()]

    cmd =
      case action do
        :acquire -> ~S|source "$1"; factory_claim_acquire "$2" "$3" "$4" "$5"|
        :release -> ~S|source "$1"; factory_claim_release "$2/$3" "$5"|
      end

    case System.cmd("bash", ["-c", cmd, "local", script | args], stderr_to_stdout: true) do
      {_, 0} -> :ok
      _ -> raise "Reconcile issue claim"
    end
  end

  def approval(target, model) do
    {root, dir, b} = context(target)
    if b, do: dispatch!(b)
    checkpoint = File.read!(Path.join(root, "local-handoff.json"))

    approval_for(model, dir, b, checkpoint)
  end

  defp approval_for(model, dir, b, checkpoint) do
    :crypto.hash(:sha256, :erlang.term_to_binary({model, identity(dir, b), checkpoint, b}))
    |> Base.encode16(case: :lower)
  end

  def decide(root, model, digest, verdict)
      when verdict in ["approve", "deny"] and root != "manual" do
    {_, _, b} = context(root)
    unless approval(root, model) == digest, do: raise("Plan changed")

    File.write!(
      Path.join(root, "local-decision.json"),
      JSON.encode!(%{
        operation: "local.workspace-write",
        session: b["session"],
        digest: digest,
        verdict: verdict,
        expires: System.system_time(:second) + 600
      }),
      [:exclusive, :sync]
    )
  end

  defp with_claim(nil, _attempt, fun), do: fun.()

  defp with_claim(b, attempt, fun) do
    claim!(b, :acquire)

    try do
      lock = Path.join(b["work"], ".controller-lock")
      File.mkdir!(lock)

      try do
        fun.()
      rescue
        e ->
          if !Process.get(attempt),
            do: File.rmdir!(lock)

          reraise e, __STACKTRACE__
      end

      unless Process.get(attempt), do: File.rmdir!(lock)
    rescue
      e ->
        if !Process.get(attempt),
          do: claim!(b, :release)

        reraise e, __STACKTRACE__
    end

    unless Process.get(attempt), do: claim!(b, :release)
  end

  def start(target, model, approved, timeout \\ 300_000) when timeout in 1..300_000 do
    {root, dir, b} = context(target)
    checkpoint = File.read!(Path.join(root, "local-handoff.json"))
    data = JSON.decode!(checkpoint)
    notes = Map.new(@fields, fn key -> {key, checked!(data[key])} end)

    unless is_binary(data["attempt"]) and Regex.match?(~r/\A[A-F0-9]{32}\z/, data["attempt"]) and
             Map.delete(data, "attempt") == Map.merge(identity(dir, b), notes),
           do: raise("Checkpoint mismatch. Reconcile branch and run.")

    preflight!(model)
    System.find_executable("codex") || raise "Install Codex first"
    home = Path.join(root, "local-home-" <> data["attempt"])
    if b, do: dispatch!(b)

    if approved != approval_for(model, dir, b, checkpoint),
      do: raise("Approval missing or changed")

    workspace_lock = Path.join(git(dir, ~w(rev-parse --absolute-git-dir)), "local-writer.lock")
    File.mkdir!(workspace_lock)
    intent = Path.join(root, if(b, do: "continuation.json", else: "local-session.json"))

    attempt = make_ref()

    try do
      with_claim(b, attempt, fn ->
        if b do
          dispatch!(b)

          unless WorkerContinuation.unchanged_under_lock?(b),
            do: raise("Reconcile changed worker state")
        else
          manual!(dir)
        end

        preflight!(model)

        unless Map.delete(data, "attempt") == Map.merge(identity(dir, b), notes) and
                 approved == approval_for(model, dir, b, checkpoint) and
                 checkpoint == File.read!(Path.join(root, "local-handoff.json")),
               do: raise("Checkpoint changed while acquiring claim")

        if b do
          :ok = FactoryRun.continuation_session!(b, :local, approved)
        end

        File.write!(
          intent,
          JSON.encode!(%{
            model: model,
            issue: b["issue"],
            session: b["session"],
            approval: approved
          }),
          [:exclusive, :sync]
        )

        Process.put(attempt, true)

        File.mkdir!(home)
        File.chmod!(home, 0o700)

        prompt = """
        Continue this reviewed task in place. Inspect the diff and run relevant checks.
        Leave changes uncommitted for operator review. No publication, tracker operations
        or changes to factory records. Summarize results and remaining work.
        #{JSON.encode!(notes)}
        """

        args = [Path.join(__DIR__, "local-worker.sh"), dir, home, model, prompt]

        code = FactoryRun.supervise!(System.find_executable("bash"), args, timeout, :stdio)
        if code != 0, do: raise("Reconcile local worker and retained intent before retry")
      end)
    rescue
      e ->
        if !Process.get(attempt), do: File.rmdir!(workspace_lock)
        reraise e, __STACKTRACE__
    after
      Process.delete(attempt)
    end

    IO.puts(
      "Local session exited with requested model #{model}. Reconcile descendants, locks and claims before any reuse. Review changes and verify checks."
    )
  end

  def main(["decide", root, verdict, digest | models]) when length(models) <= 1,
    do: decide(root, select_model!(models), digest, verdict)

  def main(["save", target]) do
    save(target, Map.new(@fields, fn key -> {key, IO.gets("#{key}> ") |> String.trim()} end))
  end

  def main(["plan", target | models]) when length(models) <= 1 do
    model = select_model!(models)
    preflight!(model)
    IO.puts(:stderr, "Selected local model #{model}")
    IO.puts(approval(target, model))
  end

  def main(["start", target, "--confirmed-stopped-and-reviewed", digest | models])
      when length(models) <= 1,
      do: start(target, select_model!(models), digest)

  def main(_),
    do: raise("Use save or start with manual or absolute run root and confirm stopped worker")
end

if System.get_env("LOCAL_HANDOFF_TEST") != "1" do
  try do
    LocalHandoff.main(System.argv())
  rescue
    e in [RuntimeError, File.Error] ->
      IO.puts(:stderr, Exception.message(e))
      System.halt(1)

    _ ->
      IO.puts(:stderr, "Inspect checkpoint, Git state and local launcher before retry")
      System.halt(1)
  end
end
