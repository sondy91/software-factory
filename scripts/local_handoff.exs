System.put_env("FACTORY_RUN_TEST", "1")
unless Code.ensure_loaded?(FactoryRun), do: Code.require_file("factory_run.exs", __DIR__)

defmodule LocalHandoff do
  @model "qwen3.8:27b-mlx"
  @fields ~w(task changes tests remaining next)

  defp git(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir)
    String.trim_trailing(out)
  end

  defp context("manual") do
    dir = git(".", ~w(rev-parse --show-toplevel))

    if File.exists?(Path.expand("../../run.json", dir)) or
         File.exists?(Path.join(dir, ".factory-worker-report.json")),
       do: raise("Use the factory run root for claimed work")

    {git(dir, ~w(rev-parse --absolute-git-dir)), dir, nil}
  end

  defp context(root) do
    b = FactoryRun.stopped_worker!(root)

    if File.lstat(Path.join(root, "continuation.json")) != {:error, :enoent},
      do: raise("Reconcile existing continuation")

    {root, b["workspace"], b}
  end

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

  defp checked!(value) do
    unless is_binary(value) and byte_size(value) in 1..500 and String.trim(value) != "" and
             not Regex.match?(
               ~r/[\x00-\x1f\x7f]|bearer |password|secret|token\s*[:=]|api[_-]?key|gh[pousr]_|github_pat_|lin_api_|\bsk-|-----BEGIN|:\/\/|[\w-]{40,}/i,
               value
             ),
           do: raise("Use short plain summaries without credentials or logs")

    value
  end

  def save(target, notes) do
    {root, dir, b} = context(target)
    data = Map.new(@fields, fn key -> {key, checked!(notes[key])} end)
    path = Path.join(root, "local-handoff.json")

    File.open!(path, [:write, :exclusive], fn f ->
      File.chmod!(path, 0o600)
      :ok = IO.binwrite(f, JSON.encode!(Map.merge(identity(dir, b), data)))
    end)

    IO.puts(path)
  end

  def preflight!("mtplx/" <> model) do
    unless Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9._-]*\z/, model),
      do: raise("Specify mtplx/ followed by a local model ID")

    with {body, 0} <-
           System.cmd("curl", ~w(-q -fs --noproxy * --max-time 3 http://127.0.0.1:8000/v1/models)),
         {:ok, %{"data" => models}} when is_list(models) <- JSON.decode(body),
         true <- Enum.any?(models, &match?(%{"id" => ^model, "owned_by" => "mtplx"}, &1)) do
      :ok
    else
      _ -> raise "Check MTPLX on loopback port 8000 and the served model ID. Checkpoint retained."
    end
  end

  def preflight!(model) do
    unless Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9._-]*:[a-zA-Z0-9._-]+\z/, model),
      do: raise("Specify an installed name:tag")

    case System.cmd("curl", ~w(-q -fs --noproxy * --max-time 3 http://127.0.0.1:11434/api/tags)) do
      {body, 0} ->
        with {:ok, %{"models" => models}} when is_list(models) <- JSON.decode(body),
             true <- Enum.any?(models, &(is_map(&1) and &1["name"] == model)) do
          :ok
        else
          _ -> raise "Check ollama list and install or select #{model}. Checkpoint retained."
        end

      _ ->
        raise "Check Ollama at 127.0.0.1:11434 with codex-local status. Checkpoint retained."
    end
  end

  def start(target, model \\ @model) do
    {root, dir, b} = context(target)
    data = JSON.decode!(File.read!(Path.join(root, "local-handoff.json")))
    notes = Map.new(@fields, fn key -> {key, checked!(data[key])} end)

    unless data == Map.merge(identity(dir, b), notes),
      do: raise("Checkpoint mismatch. Reconcile branch and run.")

    preflight!(model)
    launcher = System.find_executable("codex-local") || raise "Install codex-local first"
    {real, 0} = System.cmd("realpath", [launcher])
    home = Path.expand("../../home", String.trim(real))
    unless File.regular?(Path.join(home, "config.toml")), do: raise("Check codex-local home")
    if b && !WorkerContinuation.unchanged?(b), do: raise("Reconcile changed worker state")
    intent = Path.join(root, if(b, do: "continuation.json", else: "local-session.json"))

    File.write!(intent, JSON.encode!(%{model: model, issue: b["issue"], session: b["session"]}), [
      :exclusive
    ])

    prompt = """
    Continue this reviewed task in place. Inspect the diff and run relevant checks.
    Leave changes uncommitted for operator review. No publication, tracker operations
    or changes to factory records. Summarize results and remaining work.
    #{JSON.encode!(notes)}
    """

    args =
      [Path.join(__DIR__, "local-worker.sh"), dir, home, model, prompt] ++
        if(b, do: [b["work"], b["issue_id"]], else: [])

    code = FactoryRun.supervise!(System.find_executable("bash"), args, 300_000, :stdio)
    if code != 0, do: raise("Reconcile local worker and retained intent before retry")

    IO.puts(
      "Local session exited with requested model #{model}. Review changes and verify checks."
    )
  end

  def main(["save", target]) do
    save(target, Map.new(@fields, fn key -> {key, IO.gets("#{key}> ") |> String.trim()} end))
  end

  def main(["start", target, "--confirmed-stopped-and-reviewed" | models])
      when length(models) <= 1,
      do: start(target, List.first(models, @model))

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
