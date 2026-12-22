unless Code.ensure_loaded?(FactoryRun) do
  System.put_env("FACTORY_RUN_TEST", "1")
  Code.require_file("factory_run.exs", __DIR__)
end

defmodule FactoryQueue do
  @repo "sondy91/software-factory"
  @issue_url "https://linear.app/austins-personal-workspace/issue/"
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/

  def directory,
    do: Path.join(System.user_home!(), "Library/Application Support/SoftwareFactory/queue")

  def discover! do
    case System.cmd("node", [Path.join(__DIR__, "factory-preflight.mjs"), "--queue"],
           stderr_to_stdout: true
         ) do
      {output, 0} -> JSON.decode!(output)
      _ -> raise "Queue lookup failed; check Linear connectivity and credentials"
    end
  end

  def preview(root, rows) do
    {candidate, skipped} =
      Enum.reduce(rows, {nil, []}, fn row, {candidate, skipped} ->
        %{"id" => id, "issue" => issue, "reasons" => reasons} = row

        unless Regex.match?(@uuid, id) and Regex.match?(~r/\AAS-[0-9]+\z/, issue),
          do: raise("Invalid queue issue identity")

        reasons =
          if occupied?(dispatch_path(root, id)),
            do: reasons ++ ["Already attempted; inspect the dispatch record."],
            else: reasons

        cond do
          reasons != [] ->
            {candidate, [%{issue: issue, reasons: reasons} | skipped]}

          is_nil(candidate) ->
            {row, skipped}

          true ->
            {candidate,
             [%{issue: issue, reasons: ["A higher-ranked issue is eligible."]} | skipped]}
        end
      end)

    %{candidate: candidate, skipped: Enum.reverse(skipped), busy: occupied?(active_path(root))}
  end

  def dry_run(root, rows) do
    preview = preview(root, rows)
    {shown, omitted} = preview.skipped |> Enum.sort_by(&length(&1.reasons)) |> Enum.split(25)
    %{candidate: preview.candidate, busy: preview.busy, skipped: shown, omitted: length(omitted)}
  end

  def run_once!(root, upstream, discover \\ &discover!/0, launch \\ &launch!/1) do
    private_dir!(root)
    private_dir!(Path.join(root, "dispatches"))
    private_dir!(Path.join(root, "runs"))

    case File.mkdir(active_path(root)) do
      :ok ->
        :ok

      {:error, :eexist} ->
        raise "Queue has an active or unreconciled dispatch; inspect #{active_path(root)}"

      {:error, reason} ->
        raise "Cannot claim queue: #{reason}"
    end

    try do
      handle_candidate!(root, upstream, preview(root, discover.()).candidate, launch)
    after
      # An empty lock means no dispatch intent was recorded. Otherwise a crash/error
      # must leave it in place until an operator has reconciled the entire process tree.
      _ = File.rmdir(active_path(root))
    end
  end

  defp handle_candidate!(_root, _upstream, nil, _launch), do: :idle

  defp handle_candidate!(root, upstream, %{"id" => id, "issue" => issue}, launch) do
    dispatch = dispatch_path(root, id)
    claim = Path.join([Path.dirname(root), "claims", id])
    unless File.lstat(claim) == {:error, :enoent}, do: raise("Issue already claimed")

    run =
      Path.join([
        root,
        "runs",
        issue <> "-" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))
      ])

    intent = %{
      issue_id: id,
      issue: issue,
      run: run,
      runner_pid: System.pid(),
      started_at: DateTime.utc_now()
    }

    write_new!(Path.join(active_path(root), "intent.json"), intent)
    File.mkdir!(dispatch)
    write_new!(Path.join(dispatch, "intent.json"), intent)

    outcome =
      try do
        opts = %{
          issue_id: id,
          issue_url: @issue_url <> issue,
          repo: @repo,
          base: "main",
          upstream: upstream,
          root: run,
          timeout: 900,
          queue: true
        }

        case launch.(opts) do
          :blocked -> :blocked
          _ -> :ready_for_review
        end
      rescue
        _ -> :needs_attention
      end

    write_new!(Path.join(dispatch, "outcome.json"), %{status: outcome})

    if outcome in [:ready_for_review, :blocked],
      do: File.rm!(Path.join(active_path(root), "intent.json"))

    {outcome, issue, run}
  end

  defp launch!(opts) do
    case FactoryRun.start!(opts) do
      {:blocked, _} -> :blocked
      _ -> FactoryRun.snapshot!(opts.root)
    end
  end

  defp occupied?(path) do
    case File.lstat(path) do
      {:error, :enoent} -> false
      {:ok, _} -> true
      {:error, reason} -> raise "Cannot inspect queue state: #{reason}"
    end
  end

  defp active_path(root), do: Path.join(root, "active")
  defp dispatch_path(root, id), do: Path.join([root, "dispatches", id])

  defp private_dir!(path) do
    File.mkdir_p!(path)

    unless match?({:ok, %{type: :directory}}, File.lstat(path)),
      do: raise("Unsafe queue directory")

    File.chmod!(path, 0o700)
  end

  defp write_new!(path, value) do
    File.open!(path, [:write, :exclusive], fn file ->
      File.chmod!(path, 0o600)
      :ok = IO.binwrite(file, JSON.encode!(value))
      :ok = :file.sync(file)
    end)
  end

  def watch!(root, upstream) do
    case run_once!(root, upstream) do
      {:needs_attention, _, _} = result ->
        result

      result ->
        show(result)
        Process.sleep(60_000)
        watch!(root, upstream)
    end
  end

  def show(:idle), do: IO.puts("No eligible unattempted issue.")
  def show({status, issue, root}), do: IO.puts("#{status}: #{issue} (#{root})")
end

if System.get_env("FACTORY_QUEUE_TEST") != "1" do
  try do
    root = FactoryQueue.directory()

    case System.argv() do
      ["dry-run"] ->
        IO.puts(JSON.encode!(FactoryQueue.dry_run(root, FactoryQueue.discover!())))

      [mode, upstream] when mode in ["run-once", "watch"] ->
        unless Path.type(upstream) == :absolute and File.dir?(upstream),
          do: raise("Provide the absolute path to the pinned and patched Symphony checkout.")

        codex_home =
          case System.get_env("CODEX_HOME") do
            nil -> Path.join(System.user_home!(), ".software-factory-eval/codex")
            "" -> Path.join(System.user_home!(), ".software-factory-eval/codex")
            value -> value
          end

        unless Path.type(codex_home) == :absolute and File.dir?(codex_home),
          do:
            raise(
              "Use an existing absolute CODEX_HOME directory (default: ~/.software-factory-eval/codex). Authenticate it first."
            )

        System.put_env("CODEX_HOME", codex_home)

        case System.cmd("node", [Path.join(__DIR__, "factory-preflight.mjs"), "--require-writer"],
               stderr_to_stdout: true
             ) do
          {_, 0} -> :ok
          {message, _} -> raise String.trim(message)
        end

        result =
          if mode == "watch",
            do: FactoryQueue.watch!(root, upstream),
            else: FactoryQueue.run_once!(root, upstream)

        FactoryQueue.show(result)
        if match?({:needs_attention, _, _}, result), do: System.halt(1)

      _ ->
        raise "Use dry-run, run-once <patched-symphony>, or watch <patched-symphony>."
    end
  rescue
    error ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
