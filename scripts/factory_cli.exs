unless Code.ensure_loaded?(FactoryQueue) do
  System.put_env("FACTORY_QUEUE_TEST", "1")
  Code.require_file("factory_queue.exs", __DIR__)
end

defmodule FactoryCLI do
  @help """
  Usage: factory <command>

    status              Service, queue, and latest run
    doctor              Check setup and credentials
    queue               Issues waiting to run
    check AS-123        Why an issue will or will not run
    run AS-123          Run one issue now
    runs                Recent runs
    show AS-123         Details of one run
    logs AS-123         Controller and worker logs
    publish AS-123      Review, commit, and open a draft PR
    retry AS-123        Allow one more attempt
    release             Clear a held queue
    pause | resume      Stop or start automatic pickup
  """

  def context do
    state = FactoryOps.state_root()
    service = System.get_env("FACTORY_SERVICE_ROOT") || Path.join(state, "service")

    %{
      queue: Path.join(state, "queue"),
      service: service,
      config: FactoryOps.read(Path.join(service, "service.json")) || %{},
      ask: &IO.gets/1
    }
  end

  def main([], _ctx), do: IO.write(@help)
  def main([help], _ctx) when help in ["help", "-h", "--help"], do: IO.write(@help)

  def main(["status"], ctx) do
    status = FactoryOps.read(Path.join(ctx.service, "status.json")) || %{}
    current = FactoryOps.read(Path.join(ctx.service, "current.json")) || %{}
    held = held(ctx)
    running? = held && running?(held)

    state =
      cond do
        running? -> "running #{held["issue"]}"
        held -> "HELD on #{held["issue"] || "an unknown run"}"
        File.exists?(Path.join(ctx.service, "paused")) -> "paused"
        ctx.config == %{} -> "not installed"
        true -> status["phase"] || "unknown"
      end

    line("Service", state)
    if current["sha"], do: line("Release", String.slice(current["sha"], 0, 8))
    if status["time"], do: line("Last poll", when_text(status["time"]))
    if status["message"] && !held, do: line("Message", status["message"])

    if match?(%{"result" => "failed"}, status["update"]),
      do: line("Update", status["update"]["error"])

    if d = FactoryQueue.deferral(ctx.queue),
      do: line("Hosted", "deferred until #{d["until_text"]} (usage limit)")

    if held && !running? do
      failure = failure_for(ctx, held["run"])
      if failure, do: line("Reason", failure["message"])
      line("Next", "factory show #{held["issue"]}, then factory release")
    end

    case FactoryQueue.dispatches(ctx.queue) do
      [latest | _] -> line("Latest", "#{latest["issue"]} #{label(latest)}")
      [] -> line("Latest", "no runs yet")
    end

    extra_status(ctx)
  end

  def main(["doctor"], ctx) do
    config = ctx.config
    codex = config["codex_home"] || Path.join(System.user_home!(), ".software-factory/codex")

    symphony = config["symphony"] || ""

    checks =
      [
        {"service.json", fn -> config != %{} end},
        {"Linear key file", fn -> File.regular?(config["key_file"] || "") end},
        {"Codex login", fn -> File.regular?(Path.join(codex, "auth.json")) end},
        {"Symphony checkout", fn -> File.dir?(Path.join(symphony, "elixir")) end},
        {"LaunchAgent loaded",
         fn ->
           ok?("launchctl", ["print", "gui/#{uid()}/com.sondy91.software-factory"])
         end},
        {"GitHub CLI login", fn -> ok?("gh", ["auth", "status"]) end},
        {"GitHub SSH access",
         fn ->
           ok?("git", [
             "ls-remote",
             "--exit-code",
             "git@github.com:sondy91/software-factory.git",
             "refs/heads/main"
           ])
         end},
        {"Git identity", fn -> ok?("git", ["config", "--global", "user.email"]) end},
        {"Linear reachable",
         fn ->
           creds!(ctx)
           is_list(FactoryQueue.discover!())
         end},
        {"Queue is clear", fn -> is_nil(held(ctx)) end},
        {"Hosted Codex not deferred", fn -> is_nil(FactoryQueue.deferral(ctx.queue)) end}
      ] ++
        for(
          tool <- ~w(codex node npm git gh),
          do: {"#{tool} installed", fn -> !!System.find_executable(tool) end}
        ) ++
        extra_checks(ctx)

    failed =
      Enum.count(checks, fn {name, check} ->
        passed =
          try do
            check.() == true
          rescue
            _ -> false
          end

        IO.puts("#{if passed, do: "ok  ", else: "FAIL"}  #{name}")
        !passed
      end)

    if failed > 0, do: raise("#{failed} check(s) failed")
  end

  def main(["queue"], ctx) do
    creds!(ctx)
    rows = FactoryQueue.discover!()
    preview = FactoryQueue.preview(ctx.queue, rows)
    if preview.busy, do: IO.puts("The queue is busy or held. See: factory status")

    case preview.candidate do
      nil -> IO.puts("Nothing is ready to run.")
      row -> IO.puts("Next: #{row["issue"]}#{model_note(row)}")
    end

    # Hide issues that were never offered to the factory.
    for %{issue: issue, reasons: reasons} <- preview.skipped,
        not Enum.any?(reasons, &(&1 =~ "opt-in label")),
        "Issue must be in Todo." not in reasons do
      IO.puts("  #{issue}: #{Enum.join(reasons, " ")}")
    end

    :ok
  end

  def main(["check", issue], ctx) do
    found = lookup!(ctx, issue)
    IO.puts("#{found["issue"]}  #{found["title"]}  [#{found["state"]}]")

    case reasons_for(ctx, found) do
      [] -> IO.puts("Ready to run#{model_note(found)}.")
      reasons -> Enum.each(reasons, &IO.puts("  - #{&1}"))
    end

    :ok
  end

  def main(["run", issue], ctx) do
    found = lookup!(ctx, issue)

    case reasons_for(ctx, found) do
      [] -> :ok
      reasons -> raise "#{issue} cannot run: #{Enum.join(reasons, " ")}"
    end

    IO.puts("Running #{issue}. Follow along with: factory logs #{issue}")

    result =
      FactoryQueue.run_once!(
        ctx.queue,
        ctx.config["symphony"] || raise("service.json has no symphony path"),
        fn -> Enum.filter(FactoryQueue.discover!(), &(&1["issue"] == issue)) end,
        &FactoryQueue.launch!/1,
        hooks(ctx)
      )

    case result do
      :idle -> raise "#{issue} is no longer eligible."
      {:ready_for_review, _, _} -> IO.puts("#{issue} finished. Next: factory publish #{issue}")
      {:blocked, _, _} -> IO.puts("#{issue} is parked. See: factory show #{issue}")
      {:deferred, _, _} -> IO.puts("Usage limit reached. #{issue} will retry after the reset.")
      {_, _, _} -> raise "Queue held on #{issue}. See: factory show #{issue}"
    end
  end

  def main(["runs"], ctx) do
    case FactoryQueue.dispatches(ctx.queue) do
      [] ->
        IO.puts("No runs yet.")

      runs ->
        for run <- runs do
          IO.puts(
            "#{String.pad_trailing(run["issue"], 8)} #{when_text(run["started_at"])}  #{label(run)}"
          )
        end
    end

    :ok
  end

  def main(["show", issue], ctx) do
    run = find!(ctx, issue)
    dir = run["run"]
    state = FactoryOps.read(Path.join(dir, "run.json")) || %{}
    report = FactoryOps.read(Path.join(dir, "report.json"))
    line("Issue", "#{issue}  #{label(run)}")
    line("Started", when_text(run["started_at"]))
    line("Folder", dir)
    if state["workspace"], do: line("Workspace", state["workspace"])
    if state["model"], do: line("Model", state["model"])

    if failure = failure_for(ctx, dir) do
      line("Failure", failure["message"])

      if failure["reason"] not in [failure["message"], "No reason was recorded."],
        do: line("Detail", failure["reason"])
    end

    if report do
      line("Summary", report["summary"])
      line("Tests", report["tests"])
      if report["improvement"] != "none", do: line("Improve", report["improvement"])
    end

    review = FactoryOps.read(Path.join(dir, "operator-review.json")) || %{}

    for p <- review["proposals"] || [] do
      line("Note", "#{p["observation"]} -> #{p["remedy"]}")
    end

    if commit = FactoryOps.read(Path.join(dir, "commit.json")),
      do: line("Commit", commit["commit"])

    if ledger = FactoryOps.read(Path.join(dir, "independent-review.json")) do
      last = List.last(ledger["rounds"] || []) || %{}

      line(
        "Review",
        "#{last["decision"] || "in progress"} #{get_in(last, ["report", "summary"]) || last["intervention"]}"
      )
    end

    extra_show(dir)
  end

  def main(["logs", issue], ctx) do
    dir = find!(ctx, issue)["run"]
    state = FactoryOps.read(Path.join(dir, "run.json")) || %{}
    outcome = FactoryOps.read(Path.join([dir, "work", ".factory-outcome.json"])) || %{}
    controller = FactoryOps.tail(Path.join(dir, "controller-output.log"), 40)

    symphony =
      dir
      |> Path.join("work/logs/log/symphony.log*")
      |> Path.wildcard()
      |> Enum.filter(&Regex.match?(~r/symphony\.log(\.[0-9]+)?\z/, &1))
      |> Enum.max_by(&File.stat!(&1, time: :posix).mtime, fn -> nil end)

    symphony_text = if symphony, do: FactoryOps.tail(symphony, 400), else: ""

    session =
      outcome["session_id"] ||
        case Regex.run(~r/session_id=([0-9a-f-]{36})/, symphony_text) do
          [_, id] -> id
          _ -> nil
        end

    section("Controller", controller)

    section(
      "Symphony",
      symphony_text
      |> String.split("\n")
      |> Enum.reject(&(&1 =~ " debug: "))
      |> Enum.take(-20)
      |> Enum.join("\n")
    )

    home = state["codex_home"] || ctx.config["codex_home"]

    worker =
      home
      |> FactoryOps.session_file(session)
      |> FactoryOps.session_events()
      |> Enum.flat_map(&worker_line/1)
      |> Enum.take(-40)
      |> Enum.join("\n")

    section("Worker", worker)
    if controller == "" and symphony_text == "", do: IO.puts("No logs yet.")
    :ok
  end

  def main([mode], ctx) when mode in ["pause", "resume"] do
    unless File.dir?(ctx.service), do: raise("The service is not installed.")
    flag = Path.join(ctx.service, "paused")

    if mode == "pause" do
      File.write!(flag, "")
      IO.puts("Paused. A run in progress will finish.")
    else
      File.rm(flag)
      IO.puts("Resumed. The next poll is within a minute.")
    end
  end

  def main(["release" | flags], ctx) when flags in [[], ["--stale-claim"]] do
    {issue, archive} = FactoryQueue.release!(ctx.queue, stale_claim: flags != [])
    IO.puts("Released the hold on #{issue}. Archived at #{archive}")
    IO.puts("To try again: factory retry #{issue}")
  end

  def main(["retry", issue], ctx) do
    creds!(ctx)
    FactoryQueue.retry!(ctx.queue, valid!(issue))
    IO.puts("#{issue} is back in Todo and will run on a later poll.")
  end

  def main(["publish", issue | rest], ctx) do
    opts =
      case OptionParser.parse(rest, strict: [message: :string, evidence: :string]) do
        {opts, [], []} -> opts
        _ -> raise "Usage: factory publish AS-123 [--message 'fix: ...'] [--evidence '...']"
      end

    creds!(ctx)
    run = find!(ctx, issue)
    publish(ctx, run, opts)
  end

  def main(_, _ctx), do: raise("Unknown command.\n\n" <> @help)

  # --- Publishing ---

  defp publish(ctx, %{"run" => dir, "issue" => issue}, opts) do
    {state, report} = FactoryRun.validate_run!(dir)

    unless File.exists?(Path.join(dir, "commit.json")) do
      {diff, digest} = FactoryRun.snapshot!(dir)
      IO.puts(diff)
      line("Summary", report["summary"])
      line("Tests", report["tests"])
      message = opts[:message] || default_message(diff, issue, title(state))
      confirm!(ctx, "Run checks and commit as \"#{message}\"?")
      FactoryRun.commit!(dir, digest, message)
    end

    saved = FactoryRun.saved_publication(dir)

    evidence =
      opts[:evidence] || saved["evidence"] ||
        "npm run qa passed on the reviewed snapshot before commit.\n\nWorker summary: #{report["summary"]}\n\nWorker-reported tests: #{report["tests"]}"

    {plan, approval} = FactoryRun.save_publication!(dir, evidence)

    case open_pr(plan) do
      nil ->
        IO.puts("\n#{plan.title} -> #{plan.repo}:#{plan.base}\n\n#{plan.body}")
        confirm!(ctx, "Push and open this public draft PR?")
        url = FactoryPublish.publish!(plan, approval)
        IO.puts("Draft PR: #{url}")
        after_publish(ctx, dir, issue, plan, approval)

      url ->
        IO.puts("PR: #{url}")
        after_publish(ctx, dir, issue, plan, approval)
    end
  end

  defp after_publish(_ctx, dir, _issue, plan, approval) do
    FactoryRun.sync_review!(dir, plan, 0, approval)
  end

  defp open_pr(plan) do
    case System.cmd(
           "gh",
           [
             "pr",
             "list",
             "--repo",
             plan.repo,
             "--head",
             plan.branch,
             "--json",
             "url",
             "--jq",
             ".[0].url // empty"
           ],
           stderr_to_stdout: true
         ) do
      {url, 0} -> if String.trim(url) == "", do: nil, else: String.trim(url)
      _ -> raise "Could not check GitHub for an existing PR."
    end
  end

  defp title(state) do
    case preflight(["--description", state["issue_id"]]) do
      {out, 0} -> JSON.decode!(out)["title"] || ""
      _ -> ""
    end
  end

  def default_message(diff, issue, title) do
    files = for [_, file] <- Regex.scan(~r/^diff --git a\/.+ b\/(.+)$/m, diff), do: file

    words =
      title |> String.downcase() |> String.replace(~r/[^a-z0-9 ._-]+/, " ") |> String.split()

    subject = words |> Enum.join(" ") |> String.slice(0, 60) |> String.trim()
    subject = if subject == "", do: "apply #{String.downcase(issue)}", else: subject

    type =
      cond do
        files != [] and Enum.all?(files, &String.ends_with?(&1, ".md")) -> "docs"
        files != [] and Enum.all?(files, &(&1 =~ ~r/test/)) -> "test"
        hd(words ++ [""]) in ~w(fix repair correct prevent stop) -> "fix"
        true -> "feat"
      end

    "#{type}: #{subject}"
  end

  defp confirm!(ctx, question) do
    case ctx.ask.("#{question} [y/N] ") do
      answer when is_binary(answer) ->
        unless String.downcase(String.trim(answer)) in ["y", "yes"], do: raise("Cancelled.")

      _ ->
        raise "Cancelled."
    end
  end

  # --- Extension points ---

  defp hooks(_ctx), do: FactoryQueue.live_hooks()
  defp extra_status(_ctx), do: :ok
  defp extra_checks(_ctx), do: []
  defp extra_show(_dir), do: :ok
  defp model_note(_row), do: ""

  # --- Helpers ---

  defp worker_line({"event_msg", %{"type" => "agent_message", "message" => m}}),
    do: [FactoryOps.clean(m, 600)]

  defp worker_line({"event_msg", %{"item" => %{"type" => "AgentMessage", "content" => c}}})
       when is_list(c),
       do: [c |> Enum.map_join(" ", &(&1["text"] || "")) |> FactoryOps.clean(600)]

  defp worker_line({"event_msg", %{"item" => %{"type" => "CommandExecution", "command" => c}}})
       when is_list(c),
       do: ["$ " <> FactoryOps.clean(List.last(c) || "", 200)]

  defp worker_line({"event_msg", %{"error" => %{"message" => m}}}),
    do: ["ERROR: " <> FactoryOps.clean(m, 600)]

  defp worker_line(_), do: []

  defp section(_, ""), do: :ok
  defp section(name, text), do: IO.puts("== #{name} ==\n#{text}\n")

  defp label(%{"run" => dir, "status" => status}) do
    cond do
      File.exists?(Path.join(dir, "cleanup.done")) -> "merged"
      status == "ready_for_review" and File.exists?(Path.join(dir, "commit.json")) -> "committed"
      status == "ready_for_review" -> "ready to publish"
      status == "blocked" -> "parked (worker needs input)"
      status == "needs_attention" -> "failed"
      true -> "in progress or interrupted"
    end
  end

  defp held(ctx) do
    active = Path.join(ctx.queue, "active")
    if File.exists?(active), do: FactoryOps.read(Path.join(active, "intent.json")) || %{}
  end

  defp running?(%{"runner_pid" => pid, "run" => run}) when is_binary(pid) do
    not Enum.any?(FactoryQueue.dispatches(Path.dirname(Path.dirname(run))), fn d ->
      d["run"] == run and d["status"] != "unknown"
    end) and match?({_, 0}, System.cmd("kill", ["-0", pid], stderr_to_stdout: true))
  end

  defp running?(_), do: false

  defp failure_for(_ctx, nil), do: nil

  defp failure_for(ctx, dir) do
    Enum.find_value(FactoryQueue.dispatches(ctx.queue), &(&1["run"] == dir && &1["failure"])) ||
      if File.dir?(dir) and not File.exists?(Path.join(dir, "report.json")) and
           Enum.any?(
             FactoryQueue.dispatches(ctx.queue),
             &(&1["run"] == dir and &1["status"] == "needs_attention")
           ),
         do: FactoryOps.diagnose(dir, "No reason was recorded.", ctx.config["codex_home"])
  end

  defp find!(ctx, issue) do
    valid!(issue)

    Enum.find(FactoryQueue.dispatches(ctx.queue), &(&1["issue"] == issue)) ||
      raise("No run found for #{issue}.")
  end

  defp valid!(issue) do
    unless Regex.match?(~r/\AAS-[0-9]+\z/, issue),
      do: raise("Use an issue identifier like AS-123.")

    issue
  end

  defp reasons_for(ctx, found) do
    case FactoryQueue.preview(ctx.queue, [found]) do
      %{skipped: [%{reasons: reasons}]} -> reasons
      %{busy: true} -> ["The queue is busy or held."]
      _ -> []
    end
  end

  defp lookup!(ctx, issue) do
    valid!(issue)
    creds!(ctx)

    case preflight(["--lookup", issue]) do
      {out, 0} -> JSON.decode!(out)
      {out, _} -> raise String.trim(out)
    end
  end

  defp preflight(args),
    do:
      System.cmd("node", [Path.join(__DIR__, "factory-preflight.mjs") | args],
        stderr_to_stdout: true
      )

  defp creds!(ctx) do
    file = ctx.config["key_file"] || raise("service.json is missing. See docs/SETUP.md.")

    case File.read(file) do
      {:ok, key} when key != "" -> System.put_env("LINEAR_API_KEY", String.trim(key))
      _ -> raise "Cannot read the Linear key file."
    end

    if home = ctx.config["codex_home"], do: System.put_env("CODEX_HOME", home)
    :ok
  end

  defp ok?(cmd, args),
    do:
      match?(
        {_, 0},
        System.cmd(cmd, args, stderr_to_stdout: true, env: [{"LINEAR_API_KEY", nil}])
      )

  defp uid, do: System.cmd("id", ["-u"]) |> elem(0) |> String.trim()

  defp when_text(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, at, _} -> FactoryQueue.local_time(DateTime.to_unix(at))
      _ -> iso
    end
  end

  defp when_text(_), do: "unknown"

  defp line(name, value), do: IO.puts("#{String.pad_trailing(name, 10)} #{value}")
end

if System.get_env("FACTORY_CLI_TEST") != "1" do
  try do
    FactoryCLI.main(System.argv(), FactoryCLI.context())
  rescue
    error ->
      IO.puts(:stderr, FactoryOps.clean(Exception.message(error), 2000))
      System.halt(1)
  end
end
