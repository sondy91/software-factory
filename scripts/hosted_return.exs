System.put_env("FACTORY_RUN_TEST", "1")
System.put_env("LOCAL_HANDOFF_TEST", "1")
unless Code.ensure_loaded?(FactoryRun), do: Code.require_file("factory_run.exs", __DIR__)
unless Code.ensure_loaded?(LocalHandoff), do: Code.require_file("local_handoff.exs", __DIR__)
unless Code.ensure_loaded?(FactoryUsage), do: Code.require_file("factory_usage.exs", __DIR__)

defmodule HostedReturn do
  @moduledoc """
  Return a stopped local attempt to hosted Codex on the same Mac.

  This is the reverse of `LocalHandoff` (AS-100). It never resumes a native
  session or starts a second writer: the local checkpoint and local intent
  are preserved as evidence, a distinct hosted return attempt is recorded,
  hosted usage is rechecked, and the hosted launcher's claim and
  controller-lock fences are reused. The delivery and publication gates are
  unchanged: nothing commits or opens a pull request.
  """

  @fields ~w(task changes tests remaining next)
  @attempt ~r/\A[A-F0-9]{32}\z/
  @digest ~r/\A[a-f0-9]{64}\z/
  @base_sha ~r/\A[0-9a-f]{40}\z/
  @local_model ~r/\A(?:mtplx|ollama)\/[a-zA-Z0-9][a-zA-Z0-9._:-]*(?:\/[a-zA-Z0-9][a-zA-Z0-9._:-]*)?\z/

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir)
    String.trim_trailing(out)
  end

  defp registry,
    do: Path.join(System.fetch_env!("HOME"), "Library/Application Support/SoftwareFactory")

  defp hash(value), do: :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)

  defp identity(dir, b) do
    %{
      "workspace" => dir,
      "branch" => git(dir, ~w(symbolic-ref --short HEAD)),
      "head" => git(dir, ~w(rev-parse HEAD)),
      "issue" => b["issue"],
      "run" => b["run"],
      "session" => b["session"],
      "issue_id" => b["issue_id"]
    }
  end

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

  defp local_checkpoint(root, dir, b) do
    path = Path.join(root, "local-handoff.json")

    case File.lstat(path) do
      {:ok, %{type: :regular}} ->
        bytes = File.read!(path)
        data = JSON.decode!(bytes)
        notes = Map.new(@fields, fn key -> {key, LocalHandoff.checked!(data[key])} end)

        unless is_binary(data["attempt"]) and Regex.match?(@attempt, data["attempt"]) and
                 Map.delete(data, "attempt") == Map.merge(identity(dir, b), notes),
               do: raise("Local checkpoint mismatch. Reconcile branch and run.")

        {bytes, data}

      _ ->
        raise("No local checkpoint. Run the local handoff first.")
    end
  end

  defp local_intent(root, b) do
    path = Path.join(root, "continuation.json")

    case File.lstat(path) do
      {:ok, %{type: :regular}} ->
        data = JSON.decode!(File.read!(path))

        unless is_binary(data["model"]) and Regex.match?(@local_model, data["model"]) and
                 data["issue"] == b["issue"] and data["session"] == b["session"] and
                 is_binary(data["approval"]) and Regex.match?(@digest, data["approval"]),
               do: raise("Local intent mismatch. Reconcile the local attempt.")

        data["model"]

      _ ->
        raise("No local intent. Reconcile the local attempt before returning.")
    end
  end

  defp base_sha(b) do
    sha = JSON.decode!(b["source"])["base_sha"]

    unless is_binary(sha) and Regex.match?(@base_sha, sha),
      do: raise("Run record has no valid base SHA")

    sha
  end

  defp source_unchanged?(b) do
    File.read(Path.join(b["root"], "run.json")) == {:ok, b["source"]} and
      File.read(Path.join(b["work"], ".factory-outcome.json")) == {:ok, b["outcome"]} and
      File.read(Path.join(b["root"], "operator-review.json")) == {:ok, b["review"]}
  rescue
    _ -> false
  end

  defp stopped?(dir, b) do
    File.lstat(Path.join(b["work"], ".controller-lock")) == {:error, :enoent} and
      File.lstat(Path.join(git(dir, ~w(rev-parse --absolute-git-dir)), "local-writer.lock")) ==
        {:error, :enoent} and
      File.lstat(Path.join([registry(), "claims", b["issue_id"]])) == {:error, :enoent}
  end

  defp binding!(root) do
    b = FactoryRun.stopped_worker!(root)
    dispatch!(b)
    dir = b["workspace"]
    {local_bytes, local} = local_checkpoint(root, dir, b)
    model = local_intent(root, b)

    unless source_unchanged?(b),
      do: raise("Reconcile changed worker state before returning to hosted Codex")

    unless stopped?(dir, b),
      do: raise("Reconcile local writer, locks and claim before returning to hosted Codex")

    {b, dir, local_bytes, local, model}
  end

  defp checkpoint!(root, dir, b, local_bytes, local, model) do
    path = Path.join(root, "hosted-return.json")

    case File.lstat(path) do
      {:ok, %{type: :regular}} ->
        bytes = File.read!(path)
        data = JSON.decode!(bytes)
        notes = Map.new(@fields, fn key -> {key, LocalHandoff.checked!(data[key])} end)

        expected =
          Map.merge(identity(dir, b), notes)
          |> Map.merge(%{
            "previous_attempt" => local["attempt"],
            "previous_model" => model,
            "previous_checkpoint_sha256" => hash(local_bytes),
            "base_sha" => base_sha(b)
          })

        unless is_binary(data["return_attempt"]) and
                 Regex.match?(@attempt, data["return_attempt"]) and
                 data["return_attempt"] != local["attempt"] and
                 Map.delete(data, "return_attempt") == expected,
               do:
                 raise(
                   "Hosted return checkpoint is stale. Reconcile the local checkpoint and save again."
                 )

        {bytes, data, notes}

      _ ->
        raise("No hosted return checkpoint. Save a checkpoint first.")
    end
  end

  def usage!(root, opts \\ []) do
    answer = FactoryUsage.check(root, "codex", [fresh: true, record: false] ++ opts)

    unless FactoryUsage.available?(answer),
      do:
        raise(
          "Hosted Codex unavailable: #{answer["reason"] || "usage check failed"}. Checkpoint retained."
        )

    answer
  end

  defp approval_for(dir, b, checkpoint, local, model) do
    :crypto.hash(
      :sha256,
      :erlang.term_to_binary(
        {"hosted/codex", identity(dir, b), checkpoint, b, local["attempt"], model}
      )
    )
    |> Base.encode16(case: :lower)
  end

  def approval(root, opts \\ []) do
    {b, dir, local_bytes, local, model} = binding!(root)
    {checkpoint, _data, _notes} = checkpoint!(root, dir, b, local_bytes, local, model)
    usage!(root, opts)
    approval_for(dir, b, checkpoint, local, model)
  end

  defp write_new!(path, contents) do
    File.open!(path, [:write, :exclusive], fn f ->
      File.chmod!(path, 0o600)
      :ok = IO.binwrite(f, contents)
      :ok = :file.sync(f)
    end)
  end

  def save(root, notes) do
    {b, dir, local_bytes, local, model} = binding!(root)

    for file <- ~w(hosted-return.json hosted-return-intent.json hosted-return-decision.json) do
      if File.lstat(Path.join(root, file)) != {:error, :enoent},
        do: raise("Reconcile prior hosted return")
    end

    data = Map.new(@fields, fn key -> {key, LocalHandoff.checked!(notes[key])} end)

    bytes =
      JSON.encode!(
        Map.merge(identity(dir, b), data)
        |> Map.merge(%{
          "previous_attempt" => local["attempt"],
          "previous_model" => model,
          "previous_checkpoint_sha256" => hash(local_bytes),
          "base_sha" => base_sha(b),
          "return_attempt" => Base.encode16(:crypto.strong_rand_bytes(16))
        })
      )

    path = Path.join(root, "hosted-return.json")
    tmp = path <> "." <> Base.encode16(:crypto.strong_rand_bytes(12))

    try do
      write_new!(tmp, bytes)
      File.ln!(tmp, path)
    after
      File.rm(tmp)
    end

    IO.puts(path)
  end

  def decide(root, digest, verdict, opts \\ []) when verdict in ["approve", "deny"] do
    {b, dir, local_bytes, local, model} = binding!(root)
    {checkpoint, _data, _notes} = checkpoint!(root, dir, b, local_bytes, local, model)
    usage!(root, opts)

    unless approval_for(dir, b, checkpoint, local, model) == digest,
      do: raise("Plan changed")

    write_new!(
      Path.join(root, "hosted-return-decision.json"),
      JSON.encode!(%{
        operation: "hosted.return",
        model: "codex",
        session: b["session"],
        digest: digest,
        verdict: verdict,
        previous_attempt: local["attempt"],
        previous_model: model,
        expires: System.system_time(:second) + 600
      })
    )
  end

  def start(root, approved, opts \\ [], timeout \\ 300_000) when timeout in 1..300_000 do
    {b, dir, local_bytes, local, model} = binding!(root)
    {checkpoint, data, notes} = checkpoint!(root, dir, b, local_bytes, local, model)

    unless Regex.match?(@digest, approved) and
             approved == approval_for(dir, b, checkpoint, local, model),
           do: raise("Approval missing or changed")

    usage!(root, opts)
    System.find_executable("codex") || raise "Install Codex first"

    decision =
      case File.lstat(Path.join(root, "hosted-return-decision.json")) do
        {:ok, %{type: :regular}} ->
          JSON.decode!(File.read!(Path.join(root, "hosted-return-decision.json")))

        _ ->
          raise("Hosted return decision missing")
      end

    unless decision["operation"] == "hosted.return" and decision["verdict"] == "approve" and
             decision["digest"] == approved and decision["session"] == b["session"] and
             decision["previous_attempt"] == local["attempt"] and
             decision["previous_model"] == model and is_integer(decision["expires"]) and
             decision["expires"] > System.system_time(:second),
           do: raise("Hosted return denied or expired")

    if File.lstat(Path.join(root, "hosted-return-intent.json")) != {:error, :enoent} or
         File.lstat(Path.join(root, "hosted-return-output.jsonl")) != {:error, :enoent},
       do: raise("Reconcile prior hosted return before retry")

    write_new!(Path.join(root, "spent-" <> approved), JSON.encode!(decision))
    write_new!(Path.join(root, "hosted-return-consumed.json"), JSON.encode!(decision))

    write_new!(
      Path.join(root, "hosted-return-intent.json"),
      JSON.encode!(%{
        attempt: data["return_attempt"],
        previous_attempt: local["attempt"],
        previous_model: model,
        model: "codex",
        issue: b["issue"],
        session: b["session"],
        approval: approved
      })
    )

    prompt = """
    Continue this reviewed task in place. This is hosted return attempt #{data["return_attempt"]}
    of local attempt #{local["attempt"]} (#{model}). Inspect the existing diff, run relevant
    checks, and update .factory-worker-report.json when finished. Leave changes uncommitted for
    operator review. No commit, publication, pull request, tracker operation or other factory
    records. Summarize results and remaining work.
    #{JSON.encode!(notes)}
    """

    code =
      FactoryRun.supervise!(
        System.find_executable("bash"),
        [Path.join(__DIR__, "continue-worker.sh"), dir, b["work"], b["issue_id"], prompt],
        timeout,
        Path.join(root, "hosted-return-output.jsonl")
      )

    if code != 0, do: raise("Reconcile hosted return and retained intent before retry")

    IO.puts(
      "Hosted return exited. Reconcile descendants, locks and claims before any reuse. Review changes and verify checks."
    )
  end

  defp read_json!(path) do
    case File.lstat(path) do
      {:ok, %{type: :regular}} -> JSON.decode!(File.read!(path))
      _ -> raise("Hosted return evidence is incomplete")
    end
  end

  # Sanitized evidence for a completed return. The caller runs host checks
  # first and passes true only when they passed; this function re-verifies
  # the durable artifacts and copies no notes, paths, digests or raw
  # output. It does not prove the launcher was real: callers use it only
  # after an unstubbed live start.
  def live_evidence!(root, head_before, checks_passed)
      when is_binary(head_before) and is_boolean(checks_passed) do
    unless checks_passed, do: raise("Host checks did not pass")

    unless Regex.match?(@base_sha, head_before),
      do: raise("Invalid head before hosted return")

    checkpoint = read_json!(Path.join(root, "hosted-return.json"))
    local = read_json!(Path.join(root, "local-handoff.json"))
    intent = read_json!(Path.join(root, "hosted-return-intent.json"))
    local_intent = read_json!(Path.join(root, "continuation.json"))
    workspace = checkpoint["workspace"]

    head =
      if is_binary(workspace) do
        try do
          git(workspace, ~w(rev-parse HEAD))
        rescue
          _ -> nil
        end
      end

    output = Path.join(root, "hosted-return-output.jsonl")

    unless head == head_before and checkpoint["head"] == head_before and
             is_binary(checkpoint["return_attempt"]) and
             Regex.match?(@attempt, checkpoint["return_attempt"]) and
             checkpoint["return_attempt"] != local["attempt"] and
             checkpoint["previous_attempt"] == local["attempt"] and
             checkpoint["previous_model"] == local_intent["model"] and
             intent["attempt"] == checkpoint["return_attempt"] and
             intent["previous_attempt"] == local["attempt"] and
             intent["previous_model"] == local_intent["model"] and
             intent["model"] == "codex" and is_binary(checkpoint["base_sha"]) and
             Regex.match?(@base_sha, checkpoint["base_sha"]) and
             File.regular?(output) and
             File.lstat(Path.join(work_of(checkpoint), ".controller-lock")) ==
               {:error, :enoent} and
             File.lstat(
               Path.join(git(workspace, ~w(rev-parse --absolute-git-dir)), "local-writer.lock")
             ) == {:error, :enoent} and
             File.lstat(Path.join([registry(), "claims", checkpoint["issue_id"]])) ==
               {:error, :enoent} and
             Enum.all?(
               ~w(commit.json resolution.json access-session.jsonl),
               &(File.lstat(Path.join(root, &1)) == {:error, :enoent})
             ),
           do: raise("Hosted return evidence mismatch")

    %{
      "simulated" => false,
      "issue" => checkpoint["issue"],
      "previous_attempt" => local["attempt"],
      "return_attempt" => checkpoint["return_attempt"],
      "previous_model" => local_intent["model"],
      "model" => "codex",
      "head" => head_before,
      "base_sha" => checkpoint["base_sha"],
      "host_checks_passed" => true,
      "publication" => "none",
      "duplicate_writer" => false
    }
  end

  defp work_of(checkpoint), do: Path.dirname(checkpoint["workspace"])

  def write_live_evidence!(root, head_before, checks_passed) do
    evidence = live_evidence!(root, head_before, checks_passed)
    write_new!(Path.join(root, "hosted-return-evidence.json"), JSON.encode!(evidence))
    evidence
  end

  def main(["save", root]) do
    save(root, Map.new(@fields, fn key -> {key, IO.gets("#{key}> ") |> String.trim()} end))
  end

  def main(["plan", root]) do
    usage!(root)
    IO.puts(:stderr, "Selected hosted model codex")
    IO.puts(approval(root))
  end

  def main(["decide", root, verdict, digest]), do: decide(root, digest, verdict)

  def main(["start", root, "--confirmed-stopped-and-reviewed", digest]), do: start(root, digest)

  def main(_),
    do:
      raise(
        "Use save, plan, decide or start with an absolute run root and confirm the local writer stopped"
      )
end

if System.get_env("HOSTED_RETURN_TEST") != "1" do
  try do
    HostedReturn.main(System.argv())
  rescue
    e in [RuntimeError, File.Error] ->
      IO.puts(:stderr, Exception.message(e))
      System.halt(1)

    _ ->
      IO.puts(:stderr, "Inspect checkpoint, Git state and hosted launcher before retry")
      System.halt(1)
  end
end
