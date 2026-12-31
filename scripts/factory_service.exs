defmodule FactoryService do
  @repo "sondy91/software-factory"
  @remote "git@github.com:#{@repo}.git"
  @sha ~r/\A[0-9a-f]{40}\z/

  def status(root, queue) do
    %{
      current: read(root, "current.json"),
      last_poll: read(root, "status.json"),
      last_dispatch: read(root, "last-dispatch.json"),
      paused: File.exists?(Path.join(root, "paused")),
      queue_held: held?(queue),
      queue_intent: read(Path.join(queue, "active"), "intent.json")
    }
  end

  def poll!(root, queue, ops, mode) do
    cond do
      held?(queue) ->
        record(root, "held")

      mode == :tick and File.exists?(Path.join(root, "paused")) ->
        record(root, "paused")

      true ->
        current = read(root, "current.json")
        {selected, update} = refresh(root, queue, ops, mode, current)

        if mode == :tick and not is_nil(selected) and not held?(queue) and
             not File.exists?(Path.join(root, "paused")) do
          dispatch(root, ops, selected["sha"], update)
        else
          record(root, if(selected, do: "idle", else: "unavailable"), update)
        end
    end
  end

  def rollback!(root, queue, ops) do
    ensure_clear!(queue)
    %{"sha" => sha, "previous" => previous} = read(root, "current.json")
    unless is_binary(previous), do: raise("No previous release is recorded")
    ops.validate.(previous)
    ops.health.(previous)
    ensure_clear!(queue)
    write!(root, "current.json", %{sha: previous, previous: nil, rejected: sha})
    record(root, "rolled_back")
  end

  defp refresh(root, queue, ops, mode, current) do
    try do
      main = sha!(ops.main.())

      target =
        case mode do
          {:seed, _} when not is_nil(current) -> raise "Service is already initialized"
          {:seed, requested} -> sha!(requested)
          _ -> main
        end

      case current do
        %{"sha" => ^target} ->
          {current, %{"result" => "unchanged", "target" => target}}

        %{"rejected" => ^target} ->
          {current, %{"result" => "quarantined", "target" => target}}

        _ ->
          if target != main, do: ops.ancestor.(target, main)
          if current, do: ops.ancestor.(current["sha"], target)
          ops.ci.(target)
          ops.stage.(target)
          ops.validate.(target)
          ops.health.(target)
          ensure_clear!(queue)

          write!(root, "current.json", %{
            sha: target,
            previous: current && current["sha"],
            rejected: current && current["rejected"]
          })

          {read(root, "current.json"), %{"result" => "promoted", "target" => target}}
      end
    rescue
      error -> {current, %{"result" => "failed", "error" => Exception.message(error)}}
    end
  end

  defp dispatch(root, ops, sha, update) do
    try do
      ops.validate.(sha)
      record(root, "running", update)
      {phase, message} = ops.dispatch.(sha)

      if phase in ["ready_for_review", "needs_attention", "blocked", "deferred"] do
        write!(root, "last-dispatch.json", %{
          phase: phase,
          issue: message,
          sha: sha,
          time: DateTime.utc_now()
        })
      end

      record(root, phase, update, message)
    rescue
      error -> record(root, "error", update, Exception.message(error))
    end
  end

  defp record(root, phase, update \\ nil, message \\ nil) do
    result = %{
      phase: phase,
      time: DateTime.utc_now(),
      sha: (read(root, "current.json") || %{})["sha"],
      update: update,
      message: message
    }

    write!(root, "status.json", result)
    result
  end

  defp held?(queue) do
    case File.lstat(Path.join(queue, "active")) do
      {:error, :enoent} -> false
      _ -> true
    end
  end

  defp ensure_clear!(queue) do
    if held?(queue), do: raise("Queue has an active or unreconciled dispatch")
  end

  defp sha!(sha) do
    unless is_binary(sha) and Regex.match?(@sha, sha), do: raise("Expected a full Git commit SHA")
    sha
  end

  defp read(root, name) do
    case File.read(Path.join(root, name)) do
      {:ok, content} -> JSON.decode!(content)
      {:error, :enoent} -> nil
      {:error, reason} -> raise "Cannot read #{name}: #{reason}"
    end
  end

  defp write!(root, name, value) do
    target = Path.join(root, name)
    temporary = target <> "." <> Base.encode16(:crypto.strong_rand_bytes(8))

    try do
      File.open!(temporary, [:write, :exclusive], fn file ->
        File.chmod!(temporary, 0o600)
        :ok = IO.binwrite(file, JSON.encode!(value))
        :ok = :file.sync(file)
      end)

      File.rename!(temporary, target)
    after
      _ = File.rm(temporary)
    end
  end

  # Keep diagnostics on stderr and never block queue admission on cleanup.
  def cleanup_result(executable, args, checkout, key, timeout) do
    if !is_binary(key) or String.trim(key) == "", do: raise("Missing cleanup credential")

    port =
      Port.open({:spawn_executable, executable}, [
        :exit_status,
        :binary,
        args: args,
        cd: checkout,
        env: [{~c"LINEAR_API_KEY", String.to_charlist(key)}]
      ])

    collect_started(port, timeout)
  rescue
    _ -> %{error: "Cleanup did not start", not_started: true}
  end

  defp collect_started(port, timeout) do
    # A fast child may have exited already. Drain its queued output and status.
    pid =
      case Port.info(port, :os_pid) do
        {:os_pid, pid} -> pid
        nil -> nil
      end

    try do
      collect_cleanup(port, pid, System.monotonic_time(:millisecond) + timeout, "")
    after
      if Port.info(port), do: Port.close(port)
    end
  rescue
    _ -> %{error: "Cleanup unavailable"}
  end

  defp collect_cleanup(port, pid, deadline, output) do
    left = deadline - System.monotonic_time(:millisecond)

    if left <= 0 or byte_size(output) > 1_048_576 do
      if is_integer(pid) and Port.info(port, :os_pid) == {:os_pid, pid} do
        # Stop the owned tree before killing the root. Git and BEAM ports can start new process groups.
        :ok = stop_tree(pid)

        receive do
          {^port, {:exit_status, _}} -> :ok
        after
          2000 -> raise "Unconfirmed exit"
        end
      else
        raise "Cannot confirm cleanup identity"
      end

      %{cancelled: true, error: "Cleanup exceeded limit. Reconcile retained per-issue claims."}
    else
      receive do
        {^port, {:data, data}} ->
          collect_cleanup(port, pid, deadline, output <> data)

        {^port, {:exit_status, 0}} ->
          output
          |> String.split("\n", trim: true)
          |> Enum.map(fn line -> %{"decision" => _} = JSON.decode!(line) end)

        {^port, {:exit_status, _}} ->
          %{error: "Cleanup failed"}
      after
        left -> collect_cleanup(port, pid, deadline, output)
      end
    end
  end

  def dispatch_after_cleanup(root, checkout, cleanup, dispatch) do
    fence = Path.join(root, "cleanup-running")

    if File.lstat(fence) == {:error, :enoent} and
         File.regular?(Path.join(checkout, "scripts/factory_cleanup.exs")) do
      try do
        apply? = read(root, "service.json")["cleanup_after_merge"] == true
        # A crash, storage failure or unconfirmed termination cannot authorize another dispatch.
        if apply?, do: File.mkdir!(fence)
        rows = cleanup.(if(apply?, do: ["--reconcile"], else: ["--preview-next"]))
        write!(root, if(apply?, do: "cleanup-results.json", else: "cleanup-preview.json"), rows)

        if apply? and
             (is_list(rows) or match?(%{cancelled: true}, rows) or
                match?(%{not_started: true}, rows)),
           do: File.rmdir!(fence)
      rescue
        _ -> IO.puts(:stderr, "Cleanup result unavailable. Inspect service storage.")
      end
    end

    if File.lstat(fence) == {:error, :enoent},
      do: dispatch.(),
      else: {"held", "Reconcile interrupted cleanup"}
  end

  # Opt-in unattended delivery. Revisions without the script keep manual delivery.
  def deliver_then_dispatch(root, checkout, deliver, dispatch) do
    enabled? =
      read(root, "service.json")["auto_deliver"] == true and
        File.regular?(Path.join(checkout, "scripts/factory_deliver.exs"))

    if enabled? do
      {output, status} =
        try do
          deliver.()
        rescue
          error -> {Exception.message(error), 1}
        end

      write!(root, "delivery-status.json", %{
        time: DateTime.utc_now(),
        ok: status == 0,
        output: String.slice(String.replace_invalid(output), 0, 2000)
      })

      dispatch.([{"FACTORY_AUTO_DELIVER", "1"}])
    else
      dispatch.([{"FACTORY_AUTO_DELIVER", nil}])
    end
  end

  defp stop_tree(pid) do
    id = Integer.to_string(pid)

    case System.cmd("kill", ["-STOP", id], stderr_to_stdout: true) do
      {_, 0} ->
        try do
          case System.cmd("pgrep", ["-P", id], stderr_to_stdout: true) do
            {children, 0} ->
              Enum.each(String.split(children), fn child ->
                stop_tree(String.to_integer(child))
              end)

            {"", 1} ->
              :ok

            _ ->
              raise "Cannot enumerate cleanup children"
          end
        after
          {_, 0} = System.cmd("kill", ["-KILL", id], stderr_to_stdout: true)
        end

        confirm_exit!(id, 40)

      _ ->
        raise "Could not suspend cleanup process"
    end
  end

  defp confirm_exit!(id, left) do
    case System.cmd("ps", ["-p", id, "-o", "stat="], stderr_to_stdout: true) do
      {"", 1} ->
        :ok

      {state, 0} when left > 0 ->
        if String.starts_with?(String.trim(state), "Z") do
          :ok
        else
          Process.sleep(10)
          confirm_exit!(id, left - 1)
        end

      _ ->
        raise "Cannot confirm cleanup process exit"
    end
  end

  defp command!(command, args, options, error) do
    case System.cmd(command, args, [stderr_to_stdout: true] ++ options) do
      {output, 0} -> String.trim(output)
      _ -> raise error
    end
  end

  defp git!(dir, args, error), do: command!("git", ["-C", dir | args], [], error)

  defp gh!(args, error) do
    command!(
      "gh",
      args,
      [env: [{"GH_TOKEN", nil}, {"GITHUB_TOKEN", nil}, {"GH_PROMPT_DISABLED", "1"}]],
      error
    )
    |> JSON.decode!()
  end

  def ops!(root) do
    %{"repo" => repo, "symphony" => symphony, "key_file" => key_file, "codex_home" => codex_home} =
      read(root, "service.json")

    unless Enum.all?([repo, symphony, key_file, codex_home], &(Path.type(&1) == :absolute)),
      do: raise("Use absolute paths in service.json")

    revision = &Path.join([root, "revisions", sha!(&1)])

    verify = fn sha ->
      path = revision.(sha)

      unless match?({:ok, %{type: :directory}}, File.lstat(path)) and
               git!(path, ["rev-parse", "--show-toplevel", "HEAD"], "Checkout unavailable") ==
                 path <> "\n" <> sha and
               git!(
                 path,
                 ["status", "--porcelain", "--", ".", ":(exclude)erl_crash.dump"],
                 "Cannot verify checkout"
               ) == "",
             # A stray BEAM crash dump is runtime debris, not a checkout
             # change: it must not wedge every later tick (factory_service.sh
             # redirects dumps to the service root; ignore any that slip in).
             do: raise("Release checkout must be clean and checked out at #{sha}")

      path
    end

    script_command = fn sha, script, args, env ->
      key = key_file |> File.read!() |> String.trim()
      if key == "" or not File.dir?(codex_home), do: raise("Factory credentials are unavailable")

      System.cmd("elixir", ["scripts/" <> script | args],
        cd: revision.(sha),
        env: [{"LINEAR_API_KEY", key}, {"CODEX_HOME", codex_home} | env],
        stderr_to_stdout: true
      )
    end

    queue_command = fn sha, args -> script_command.(sha, "factory_queue.exs", args, []) end

    %{
      main: fn ->
        unless git!(repo, ["remote", "get-url", "origin"], "Origin unavailable") == @remote,
          do: raise("Unexpected service origin")

        git!(
          repo,
          ["fetch", "--no-tags", "origin", "refs/heads/main:refs/remotes/origin/main"],
          "Could not fetch origin/main"
        )

        git!(repo, ["rev-parse", "refs/remotes/origin/main"], "Cannot resolve origin/main")
      end,
      ancestor: fn older, newer ->
        git!(repo, ["merge-base", "--is-ancestor", older, newer], "Release history diverged")
      end,
      ci: fn sha ->
        prs = gh!(["api", "repos/#{@repo}/commits/#{sha}/pulls"], "Cannot verify release PR")

        unless Enum.any?(prs, fn pr ->
                 pr["merge_commit_sha"] == sha and is_binary(pr["merged_at"]) and
                   get_in(pr, ["base", "ref"]) == "main"
               end),
               do: raise("Release #{sha} has no matching PR merged into main")

        runs =
          gh!(
            [
              "run",
              "list",
              "--repo",
              @repo,
              "--branch",
              "main",
              "--workflow",
              "quality.yml",
              "--event",
              "push",
              "--commit",
              sha,
              "--limit",
              "1",
              "--json",
              "headSha,status,conclusion"
            ],
            "Cannot verify GitHub CI"
          )

        unless match?(
                 [%{"headSha" => ^sha, "status" => "completed", "conclusion" => "success"}],
                 runs
               ),
               do: raise("Quality CI has not succeeded for #{sha}")
      end,
      stage: fn sha ->
        path = revision.(sha)
        File.mkdir_p!(Path.dirname(path))

        if File.lstat(path) == {:error, :enoent} do
          git!(repo, ["worktree", "add", "--detach", path, sha], "Cannot stage release checkout")
        end
      end,
      validate: fn sha ->
        path = verify.(sha)
        launcher = File.read!(Path.join(path, "scripts/run-symphony-eval.sh"))
        [_, pin] = Regex.run(~r/^pin=([0-9a-f]{40})$/m, launcher) || [nil, nil]

        unless pin && git!(symphony, ["rev-parse", "HEAD"], "Cannot inspect Symphony") == pin,
          do: raise("Prepare the Symphony revision pinned by #{sha}")

        patch = Path.join(path, "eval/symphony-single-issue.patch")

        git!(
          symphony,
          ["apply", "--reverse", "--check", patch],
          "Prepare the Symphony patch required by #{sha}"
        )
      end,
      health: fn sha ->
        case queue_command.(sha, ["dry-run"]) do
          {output, 0} ->
            case JSON.decode(output) do
              {:ok, %{"busy" => false, "candidate" => _, "skipped" => skipped}}
              when is_list(skipped) ->
                :ok

              _ ->
                raise "Release queue health check returned unexpected state"
            end

          _ ->
            raise "Release queue health check failed"
        end
      end,
      dispatch: fn sha ->
        # Older rollback revisions may predate cleanup. Default to a read-only preview.
        checkout = revision.(sha)

        dispatch_after_cleanup(
          root,
          checkout,
          fn args ->
            cleanup_result(
              System.find_executable("elixir"),
              ["scripts/factory_cleanup.exs" | args],
              checkout,
              case File.read(key_file) do
                {:ok, key} -> String.trim(key)
                _ -> nil
              end,
              45_000
            )
          end,
          fn ->
            deliver_then_dispatch(
              root,
              checkout,
              fn -> script_command.(sha, "factory_deliver.exs", ["tick"], []) end,
              fn env ->
                case script_command.(sha, "factory_queue.exs", ["run-once", symphony], env) do
                  {"No eligible unattempted issue." <> _, 0} ->
                    {"idle", nil}

                  {output, exit_status} ->
                    case Regex.run(
                           ~r/^(ready_for_review|blocked|needs_attention|deferred): (AS-[0-9]+) \(/m,
                           output
                         ) do
                      [_, phase, issue] ->
                        {phase, issue}

                      _ ->
                        {"error",
                         "Queue exited with status #{exit_status}; inspect the queue state"}
                    end
                end
              end
            )
          end
        )
      end
    }
  end
end

if System.get_env("FACTORY_SERVICE_TEST") != "1" do
  try do
    [root | args] = System.argv()
    queue = Path.join(System.user_home!(), "Library/Application Support/SoftwareFactory/queue")
    paused = Path.join(root, "paused")

    result =
      case args do
        ["status"] ->
          FactoryService.status(root, queue)

        ["pause"] ->
          File.write!(paused, "")
          FactoryService.status(root, queue)

        ["resume"] ->
          case File.rm(paused) do
            :ok -> :ok
            {:error, :enoent} -> :ok
            {:error, reason} -> raise "Cannot resume: #{reason}"
          end

          FactoryService.status(root, queue)

        ["rollback"] ->
          FactoryService.rollback!(root, queue, FactoryService.ops!(root))

        [mode] when mode in ["tick", "update"] ->
          FactoryService.poll!(
            root,
            queue,
            FactoryService.ops!(root),
            String.to_existing_atom(mode)
          )

        ["seed", sha] ->
          FactoryService.poll!(root, queue, FactoryService.ops!(root), {:seed, sha})

        _ ->
          raise "Use status, pause, resume, seed <SHA>, update, tick, or rollback."
      end

    IO.puts(JSON.encode!(result))

    if args != ["tick"] and
         (result[:phase] in ["held", "unavailable", "error"] or
            match?(%{"result" => "failed"}, result[:update])),
       do: System.halt(1)
  rescue
    error ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
