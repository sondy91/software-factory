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
      {output, 0} ->
        rows = FactoryModels.annotate(JSON.decode!(output))
        rows = if auto_deliver?(), do: limit(rows, directory(), &open_prs!/0), else: rows
        route(directory(), rows)

      _ ->
        raise "Queue lookup failed; check Linear connectivity and credentials"
    end
  end

  # --- Local fallback (ADR 0008) ---

  # Move cloud work to the configured local model while its harness is out of
  # usage. Without a configured fallback, Codex rows pass through unchanged and
  # Grok rows wait, because Grok never starts without a usage check.
  def route(root, rows, opts \\ []) do
    cloud? = fn row ->
      row["reasons"] == [] and is_nil(row["local"]) and is_binary(row["id"]) and
        Regex.match?(@uuid, row["id"]) and not occupied?(dispatch_path(root, row["id"]))
    end

    config =
      if Enum.any?(rows, cloud?) do
        try do
          FactoryModels.load!(opts[:path] || FactoryModels.path())
        rescue
          error -> {:error, Exception.message(error)}
        end
      end

    case config do
      nil ->
        rows

      %{fallback: nil} = config ->
        grok? = &(cloud?.(&1) and harness(&1) == "grok")

        answer =
          if Enum.any?(rows, grok?),
            do: FactoryUsage.check(root, "grok", Keyword.put(opts, :cutoffs, config.cutoffs))

        for row <- rows do
          if grok?.(row) and not FactoryUsage.available?(answer),
            do: %{row | "reasons" => [answer["reason"]]},
            else: row
        end

      {:error, reason} ->
        for row <- rows, do: if(cloud?.(row), do: %{row | "reasons" => [reason]}, else: row)

      config ->
        usage = Keyword.put(opts, :cutoffs, config.cutoffs)

        answers =
          for row <- rows, cloud?.(row), is_nil(handoff(root, row["id"])), uniq: true do
            harness(row)
          end
          |> Map.new(&{&1, FactoryUsage.check(root, &1, usage)})

        moving? =
          Enum.any?(rows, fn row ->
            cloud?.(row) and
              (handoff(root, row["id"]) != nil or
                 not FactoryUsage.available?(answers[harness(row)]))
          end)

        local = if moving?, do: FactoryModels.fallback(config, opts)

        for row <- rows do
          pinned = if moving? and cloud?.(row), do: handoff(root, row["id"])
          answer = if cloud?.(row), do: answers[harness(row)]

          cond do
            not cloud?.(row) or (is_nil(pinned) and FactoryUsage.available?(answer)) ->
              row

            true ->
              move = Map.put(pinned || record(answer), "label", bound(row))

              case local do
                {:ok, model} ->
                  row |> Map.delete("cloud") |> Map.merge(%{"local" => model, "fallback" => move})

                {:skip, why} ->
                  %{row | "reasons" => ["#{move["reason"]} #{why}"]}
              end
          end
        end
    end
  end

  def harness(row), do: row["harness"] || "codex"
  defp bound(row), do: List.first(FactoryModels.model_labels(row["labels"])) || "hosted"

  def record(answer),
    do: %{
      "from" => answer["harness"],
      "reason" => answer["reason"],
      "until" => answer["until"],
      "until_text" => answer["until_text"]
    }

  # A run cut off by a usage limit pins its next attempt to the fallback.
  def handoff(root, id) do
    case FactoryOps.read(handoff_path(root, id)) do
      %{"from" => _, "reason" => _, "label" => _} = move -> move
      _ -> nil
    end
  end

  defp handoff_path(root, id), do: Path.join([root, "handoffs", id <> ".json"])

  # --- Unattended delivery (ADR 0007) ---

  def auto_deliver?, do: System.get_env("FACTORY_AUTO_DELIVER") == "1"

  # Hold back new work while three factory PRs are open or about to open.
  def limit(rows, root, open_prs) do
    waiting? =
      Enum.any?(rows, &(&1["reasons"] == [] and not occupied?(dispatch_path(root, &1["id"]))))

    if waiting? do
      pending =
        Enum.count(dispatches(root), fn %{"run" => run} ->
          match?(
            %{"step" => step} when step in ~w(screen commit publish),
            FactoryOps.read(Path.join(run, "delivery.json"))
          )
        end)

      reason =
        try do
          if open_prs.() + pending >= 3,
            do: "Three factory PRs are open. Merge or close one first."
        rescue
          _ -> "Could not count open factory PRs."
        end

      if reason,
        do: Enum.map(rows, &if(&1["reasons"] == [], do: %{&1 | "reasons" => [reason]}, else: &1)),
        else: rows
    else
      rows
    end
  end

  def open_prs! do
    case System.cmd(
           "gh",
           [
             "pr",
             "list",
             "--repo",
             @repo,
             "--state",
             "open",
             "--limit",
             "100",
             "--json",
             "headRefName",
             "--jq",
             ~S'[.[] | select(.headRefName | startswith("factory-eval/"))] | length'
           ],
           stderr_to_stdout: true,
           env: [{"LINEAR_API_KEY", nil}]
         ) do
      {count, 0} -> count |> String.trim() |> String.to_integer()
      _ -> raise "Could not count open factory PRs."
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

        deferred =
          if reasons == [] and is_nil(row["local"]), do: FactoryUsage.deferral(root, harness(row))

        reasons =
          if deferred,
            do: [
              "#{FactoryUsage.name(harness(row))} is deferred until #{deferred["until_text"]} (usage limit)."
            ],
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

  def deferral(root, now \\ System.os_time(:second)),
    do: FactoryUsage.deferral(root, "codex", now)

  def run_once!(root, upstream, discover \\ &discover!/0, launch \\ &launch!/1, hooks \\ %{}) do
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
      handle_candidate!(root, upstream, preview(root, discover.()).candidate, launch, hooks)
    after
      # An empty lock means no dispatch intent was recorded. Otherwise a crash/error
      # must leave it in place until an operator has reconciled the entire process tree.
      _ = File.rmdir(active_path(root))
    end
  end

  def live_hooks do
    hooks = %{notify: &FactoryOps.notify/2, requeue: &requeue!/2}
    hooks = if fallback?(), do: Map.put(hooks, :fallback, true), else: hooks
    if auto_deliver?(), do: Map.put(hooks, :deliver, true), else: hooks
  end

  defp fallback? do
    FactoryModels.load!().fallback != nil
  rescue
    _ -> false
  end

  def requeue!(id, issue) do
    case System.cmd(
           "node",
           [Path.join(__DIR__, "factory-preflight.mjs"), "--requeue", id, issue],
           stderr_to_stdout: true
         ) do
      {"Todo" <> _, 0} -> :ok
      {message, _} -> raise "Could not return #{issue} to Todo: #{String.trim(message)}"
    end
  end

  defp handle_candidate!(_root, _upstream, nil, _launch, _hooks), do: :idle

  defp handle_candidate!(root, upstream, %{"id" => id, "issue" => issue} = row, launch, hooks) do
    local = row["local"]
    dispatch = dispatch_path(root, id)
    claim = claim_path(root, id)
    unless File.lstat(claim) == {:error, :enoent}, do: raise("Issue already claimed")
    notify = Map.get(hooks, :notify, fn _, _ -> :ok end)
    requeue = Map.get(hooks, :requeue, fn _, _ -> :ok end)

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

    title = FactoryOps.title(row["title"])
    intent = if title, do: Map.put(intent, :title, title), else: intent

    notify = fn subject, body ->
      notify.(subject, if(title, do: "#{title}. #{body}", else: body))
    end

    write_new!(Path.join(active_path(root), "intent.json"), intent)
    File.mkdir!(dispatch)
    write_new!(Path.join(dispatch, "intent.json"), intent)
    File.rm(handoff_path(root, id))

    {outcome, failure} =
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

        opts =
          cond do
            local ->
              Map.merge(opts, %{local: local, timeout: FactoryModels.timeout()})

            row["cloud"] ->
              Map.merge(opts, %{cloud: row["cloud"], timeout: row["cloud"]["timeout"] || 900})

            true ->
              opts
          end

        opts = if row["fallback"], do: Map.put(opts, :fallback, row["fallback"]), else: opts

        case launch.(opts) do
          :blocked -> {:blocked, nil}
          _ -> {:ready_for_review, nil}
        end
      rescue
        error ->
          failure = FactoryOps.diagnose(run, Exception.message(error))

          fallback? = hooks[:fallback] == true

          grok? = harness(row) == "grok"

          if is_nil(local) and
               if(fallback? or grok?,
                 do: limited?(run, failure),
                 else: deferrable?(root, id, run, failure)
               ) do
            try do
              if fallback? or grok?,
                do: reconcile!(root, id, issue, run, failure, harness(row), hooks)

              defer!(root, harness(row), failure)

              if fallback? do
                move =
                  record(%{
                    "harness" => harness(row),
                    "reason" =>
                      "#{FactoryUsage.name(harness(row))} hit its usage limit during the previous attempt.",
                    "until" => failure["resets_at"],
                    "until_text" => local_time(failure["resets_at"])
                  })

                private_dir!(Path.join(root, "handoffs"))

                FactoryOps.write!(
                  handoff_path(root, id),
                  Map.merge(move, %{"label" => bound(row), "previous_run" => run})
                )
              end

              requeue.(id, issue)
              {:deferred, if(fallback?, do: Map.put(failure, "handoff", true), else: failure)}
            rescue
              problem ->
                {:needs_attention,
                 Map.put(failure, "reason", FactoryOps.clean(Exception.message(problem)))}
            end
          else
            {:needs_attention, failure}
          end
      end

    if failure do
      target = if match?({:ok, %{type: :directory}}, File.lstat(run)), do: run, else: dispatch
      FactoryOps.write!(Path.join(target, "failure.json"), Map.put(failure, "issue", issue))
    end

    deliver? = outcome == :ready_for_review and hooks[:deliver] == true

    if deliver? do
      FactoryOps.write!(Path.join(run, "delivery.json"), %{
        "issue" => issue,
        "step" => "screen",
        "since" => System.os_time(:second)
      })
    end

    write_new!(Path.join(dispatch, "outcome.json"), %{status: outcome})
    if outcome == :deferred, do: retire!(root, id, run)

    if outcome in [:ready_for_review, :blocked, :deferred],
      do: File.rm!(Path.join(active_path(root), "intent.json"))

    case outcome do
      :ready_for_review when deliver? ->
        notify.("#{issue} finished", "Delivering it automatically.")

      :ready_for_review ->
        notify.("#{issue} finished", "Review it with: factory publish #{issue}")

      :blocked ->
        notify.("#{issue} is parked", "The worker needs input: factory show #{issue}")

      :deferred ->
        next = if failure["handoff"], do: "on the local fallback", else: "later"

        notify.(
          "#{FactoryUsage.name(harness(row))} deferred",
          "Usage limit reached. #{issue} will retry #{next}."
        )

      :needs_attention ->
        notify.("Queue held on #{issue}", failure["message"])
    end

    {outcome, issue, run}
  end

  defp deferrable?(root, id, run, failure) do
    failure["code"] == "usage_limit_exceeded" and failure["untouched"] == true and
      is_integer(failure["resets_at"]) and not occupied?(claim_path(root, id)) and
      not occupied?(Path.join([run, "work", ".controller-lock"]))
  end

  defp limited?(run, failure) do
    failure["code"] == "usage_limit_exceeded" and is_integer(failure["resets_at"]) and
      not occupied?(Path.join([run, "work", ".controller-lock"]))
  end

  # Partial work stays in its own run folder. The next attempt starts clean.
  defp reconcile!(root, id, issue, run, failure, harness, hooks) do
    inspect = Map.get(hooks, :inspect, &settled/2)
    published = Map.get(hooks, :published, &published?/1)
    claim = claim_path(root, id)

    clean? =
      owned_run?(root, issue, run) and
        if harness == "grok",
          do: grok_stopped?(id, run, failure, claim),
          else: failure["worker_outcome"] == "finished" and not occupied?(claim)

    unless clean?, do: raise("#{issue} did not stop cleanly after the usage limit.")

    ensure_stopped!(run, nil, inspect)

    if Enum.any?(~w(commit.json delivery.json continuation.json), &occupied?(Path.join(run, &1))) or
         published.(id),
       do: raise("#{issue} already started delivery. Handle it by hand.")

    if harness == "grok",
      do:
        archive_claim!(
          claim,
          id,
          "Archived after a Grok usage limit in session #{failure["session_id"]}; " <>
            "the adapter and the queue confirmed that its processes ended"
        )
  end

  # A failed Grok turn leaves its claim behind. Only the claim of this exact
  # run, whose session the adapter confirmed ended, may be archived.
  defp grok_stopped?(id, run, failure, claim) do
    work = Path.join(run, "work")
    state = FactoryOps.read(Path.join(run, "run.json")) || %{}
    outcome = FactoryOps.read(Path.join(work, ".factory-outcome.json")) || %{}
    session = outcome["session_id"]

    state["harness"] == "grok" and outcome["issue_id"] == id and outcome["outcome"] == "failed" and
      failure["session_id"] == session and FactoryOps.grok_ended?(run, session) and
      match?(
        %{"status" => "failed", "code" => "usage_limit_exceeded"},
        FactoryOps.grok_result(run)
      ) and
      match?({:ok, %{type: :directory}}, File.lstat(claim)) and
      claim_record(claim, "work-root") in [work, canonical(work)] and
      Regex.match?(~r/\A[0-9]+\z/, claim_record(claim, "launcher-pid") || "")
  end

  defp claim_record(claim, name) do
    path = Path.join(claim, name)

    with {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, text} <- File.read(path) do
      String.trim_trailing(text, "\n")
    else
      _ -> nil
    end
  end

  defp canonical(path) do
    case System.cmd("sh", ["-c", ~S(cd -- "$1" && pwd -P), "sh", path], stderr_to_stdout: true) do
      {out, 0} -> String.trim_trailing(out, "\n")
      _ -> nil
    end
  end

  defp archive_claim!(claim, id, note) do
    case System.cmd(
           "bash",
           [
             "-c",
             ~S(source "$1"; factory_claim_reconcile "$2" "$3" "$4"),
             "release",
             Path.join(__DIR__, "factory_claim.sh"),
             Path.dirname(claim),
             id,
             note
           ],
           stderr_to_stdout: true
         ) do
      {_, 0} -> :ok
      {message, _} -> raise "Claim not released: #{String.trim(message)}"
    end
  end

  # Worker children can take a moment to exit after the controller.
  defp settled(run, pid, tries \\ 5) do
    case busy_processes(run, pid) do
      [] ->
        []

      found when tries <= 1 ->
        found

      _ ->
        Process.sleep(2_000)
        settled(run, pid, tries - 1)
    end
  end

  defp defer!(root, harness, failure),
    do: FactoryUsage.defer!(root, harness, failure["resets_at"], failure["message"])

  defdelegate local_time(unix), to: FactoryUsage

  defp retire!(root, id, run) do
    retired = Path.join(root, "retired")
    private_dir!(retired)
    target = Path.join(retired, Path.basename(run))
    File.rename!(dispatch_path(root, id), target)
    target
  end

  def launch!(opts) do
    FactoryOps.awake(fn ->
      case FactoryRun.start!(opts) do
        {:blocked, _} -> :blocked
        # Delivery screens the snapshot and parks only this run if it is unusable.
        _ -> unless auto_deliver?(), do: FactoryRun.snapshot!(opts.root)
      end
    end)
  end

  # --- Operator recovery ---

  def dispatches(root) do
    dir = Path.join(root, "dispatches")

    case File.ls(dir) do
      {:ok, ids} ->
        for id <- ids,
            Regex.match?(@uuid, id),
            %{"issue_id" => ^id, "issue" => issue, "run" => run} = intent <-
              [FactoryOps.read(Path.join([dir, id, "intent.json"]))],
            owned_run?(root, issue, run) do
          outcome = FactoryOps.read(Path.join([dir, id, "outcome.json"])) || %{}

          Map.merge(intent, %{
            "status" => outcome["status"] || "unknown",
            "failure" =>
              FactoryOps.read(Path.join(run, "failure.json")) ||
                FactoryOps.read(Path.join([dir, id, "failure.json"]))
          })
        end
        |> Enum.sort_by(& &1["started_at"], :desc)

      _ ->
        []
    end
  end

  defp owned_run?(root, issue, run) do
    is_binary(issue) and is_binary(run) and Regex.match?(~r/\AAS-[0-9]+\z/, issue) and
      Path.dirname(run) == Path.join(root, "runs") and
      Regex.match?(~r/\A#{issue}-[a-f0-9]{16}\z/, Path.basename(run))
  end

  def busy_processes(run, pid) do
    alive =
      if is_binary(pid) and Regex.match?(~r/\A[0-9]+\z/, pid) and
           match?({_, 0}, System.cmd("kill", ["-0", pid], stderr_to_stdout: true)),
         do: ["runner PID #{pid}"],
         else: []

    {table, 0} = System.cmd("ps", ["-axo", "pid=,command="], stderr_to_stdout: true)

    matching =
      for line <- String.split(table, "\n"),
          String.contains?(line, run),
          [found, command] <- [String.split(String.trim(line), " ", parts: 2)],
          found != System.pid(),
          do: "PID #{found}: #{String.slice(command, 0, 80)}"

    open =
      if File.dir?(run) and matching == [] do
        case System.cmd("lsof", ["-t", "+D", run], stderr_to_stdout: true) do
          {"", 1} -> []
          {pids, 0} -> ["open files held by PID #{pids |> String.split() |> Enum.join(", ")}"]
          _ -> ["process inspection failed"]
        end
      else
        []
      end

    alive ++ matching ++ open
  end

  defp ensure_stopped!(run, pid, inspect) do
    case inspect.(run, pid) do
      [] -> :ok
      found -> raise "Processes are still active: #{Enum.join(found, "; ")}"
    end
  end

  def release!(root, opts \\ []) do
    inspect = Keyword.get(opts, :inspect, &busy_processes/2)
    active = active_path(root)
    unless occupied?(active), do: raise("The queue is not held.")

    case FactoryOps.read(Path.join(active, "intent.json")) do
      %{"issue_id" => id, "issue" => issue, "run" => run} = intent ->
        unless Regex.match?(@uuid, id) and owned_run?(root, issue, run),
          do: raise("The hold record is invalid; inspect #{active}")

        ensure_stopped!(run, intent["runner_pid"], inspect)
        claim = claim_path(root, id)
        lock = Path.join([run, "work", ".controller-lock"])

        if occupied?(claim) or occupied?(lock) do
          unless opts[:stale_claim],
            do:
              raise(
                "#{issue} still has a claim or controller lock. Confirm the worker stopped, then run: factory release --stale-claim"
              )

          if occupied?(claim),
            do: archive_claim!(claim, id, "Released by operator after process inspection")

          if occupied?(lock), do: File.rmdir!(lock)
        end

        archive = Path.join(Path.dirname(root), "queue-reconciled")
        private_dir!(archive)
        target = Path.join(archive, Path.basename(run))
        if occupied?(target), do: raise("Archive already exists: #{target}")
        File.rename!(active, target)
        {issue, target}

      _ ->
        raise "The hold has no readable intent record; inspect #{active}"
    end
  end

  def retry!(root, issue, opts \\ []) do
    inspect = Keyword.get(opts, :inspect, &busy_processes/2)
    requeue = Keyword.get(opts, :requeue, &requeue!/2)
    published = Keyword.get(opts, :published, &published?/1)

    %{"issue_id" => id, "run" => run} =
      Enum.find(dispatches(root), &(&1["issue"] == issue)) ||
        raise("#{issue} has no previous attempt.")

    if occupied?(active_path(root)),
      do: raise("The queue is busy or held. Wait for it, or run: factory release")

    if occupied?(claim_path(root, id)) or
         occupied?(Path.join([run, "work", ".controller-lock"])),
       do: raise("#{issue} still has a claim or controller lock.")

    ensure_stopped!(run, nil, inspect)

    if published.(id),
      do: raise("#{issue} already has a published branch or PR. Handle it on GitHub instead.")

    requeue.(id, issue)
    retire!(root, id, run)
  end

  defp published?(id) do
    branch = "factory-eval/#{id}"

    case System.cmd(
           "gh",
           ["api", "repos/#{@repo}/pulls?state=all&head=sondy91:#{branch}", "--jq", "length"],
           stderr_to_stdout: true
         ) do
      {"0\n", 0} ->
        case System.cmd(
               "git",
               ["ls-remote", "--refs", "git@github.com:#{@repo}.git", "refs/heads/#{branch}"],
               stderr_to_stdout: true
             ) do
          {refs, 0} -> String.trim(refs) != ""
          _ -> raise "Could not check GitHub for an existing branch."
        end

      {count, 0} when count != "" ->
        true

      _ ->
        raise "Could not check GitHub for an existing PR."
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
  defp claim_path(root, id), do: Path.join([Path.dirname(root), "claims", id])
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
    case run_once!(root, upstream, &discover!/0, &launch!/1, live_hooks()) do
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

      [mode, upstream | only]
      when (mode in ["run-once", "watch"] and only == []) or
             (mode == "run-once" and length(only) == 1) ->
        unless Path.type(upstream) == :absolute and File.dir?(upstream),
          do: raise("Provide the absolute path to the pinned and patched Symphony checkout.")

        FactoryRun.codex_home!()

        case System.cmd("node", [Path.join(__DIR__, "factory-preflight.mjs"), "--require-writer"],
               stderr_to_stdout: true
             ) do
          {_, 0} -> :ok
          {message, _} -> raise String.trim(message)
        end

        discover = fn ->
          rows = FactoryQueue.discover!()
          if only == [], do: rows, else: Enum.filter(rows, &(&1["issue"] in only))
        end

        result =
          if mode == "watch",
            do: FactoryQueue.watch!(root, upstream),
            else:
              FactoryQueue.run_once!(
                root,
                upstream,
                discover,
                &FactoryQueue.launch!/1,
                FactoryQueue.live_hooks()
              )

        FactoryQueue.show(result)
        if match?({:needs_attention, _, _}, result), do: System.halt(1)

      _ ->
        raise "Use dry-run, run-once <patched-symphony> [AS-123], or watch <patched-symphony>."
    end
  rescue
    error ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
