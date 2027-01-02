unless Code.ensure_loaded?(FactoryQueue) do
  System.put_env("FACTORY_QUEUE_TEST", "1")
  Code.require_file("factory_queue.exs", __DIR__)
end

unless Code.ensure_loaded?(FactoryDeliver) do
  System.put_env("FACTORY_DELIVER_TEST", "1")
  Code.require_file("factory_deliver.exs", __DIR__)
end

unless Code.ensure_loaded?(FactoryQuestRecord),
  do: Code.require_file("factory_quest_record.exs", __DIR__)

unless Code.ensure_loaded?(FactoryQuestAdapter),
  do: Code.require_file("factory_quest_adapter.exs", __DIR__)

defmodule FactoryCLI do
  @help """
  Usage: factory <command> [arguments] [flags]

  Commands:
    status              Service state, last poll, and latest run
    decisions           Runs waiting for your decision, oldest first
    doctor              Check setup and credentials
    queue               Issues waiting to run
    check AS-123        Why an issue will or will not run
    run AS-123          Run one issue now, without waiting for automatic pickup
    runs                Recent runs
    show AS-123         Details of one run
    logs AS-123         Controller and worker logs
    publish AS-123      Review, commit, and open a draft PR
    quest AS-123        Attach a quest or record an operator criterion decision
    retry AS-123        Allow one more attempt
    adopt AS-123        Adopt an interrupted In Progress run in its preserved workspace
    release             Clear a held queue
    pause | resume      Stop or start automatic pickup
    models              Models, cloud usage, and the local fallback
    models trial [NAME] Qualify a reviewer
    inference status [PROVIDER]  Ollama/MTPLX discovery and health (read-only)
    inference check PROVIDER MODEL  Is a model installed and loaded?
    inference verify PROVIDER MODEL  Cold start, reuse, tool probe, release
    help [command]      Show this help, or help for one command
    --version | -v      Print the executing revision and service release
    version             Print the executing revision and service release

  Examples:
    factory status        Check whether the factory is polling, what it last
                          did, and whether a worker is active.
    factory run AS-123    Request an immediate run for one issue. This is
                          distinct from automatic pickup, which polls about
                          once a minute while the service is resumed.
    factory --version     Show the executing revision and whether it
                          matches the active service release.

  Help: run "factory --help", "factory help", or "factory <command> --help".
  Help works when the service is stopped or credentials are absent, exits
  successfully, and performs no factory actions.
  """

  @commands ~w(status decisions doctor queue check run runs show logs publish retry adopt release pause resume quest models inference version help)

  @command_help %{
    "status" => """
    Usage: factory status [--help]

    Purpose: Show whether the factory is polling, what it last did, and
      whether a worker is active.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).

    When idle, status shows the service phase, the time of the last poll,
      the latest run, and whether pickup is paused or the service is not
      installed. When a worker is active, status shows the running issue
      instead of an idle phase. A held queue is reported as HELD with the
      next step (factory show, then factory release).
    The Decisions section lists every blocked, parked, or failed run
      awaiting operator input with its question or problem, proposed
      remedy, and exact next command; factory decisions lists the same
      runs oldest first.
    """,
    "decisions" => """
    Usage: factory decisions [--help]

    Purpose: List every run awaiting operator input across blocked,
      parked, and needs-attention states, oldest first, with each
      run's question or problem, proposed remedy, and exact next
      command.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).
    Note: This only lists decisions. Respond through the existing
      commands shown for each run, such as factory show, factory adopt,
      factory retry, or factory publish.
    """,
    "doctor" => """
    Usage: factory doctor [--help]

    Purpose: Check setup and credentials, including the service, Linear
      key, Codex login, Symphony checkout, LaunchAgent, GitHub access, and
      installed tools.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "queue" => """
    Usage: factory queue [--help]

    Purpose: Show which eligible issues are waiting to run, what would run
      next, and why other issues are skipped.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).
    Note: This only previews the queue. It does not start a run; automatic
      pickup polls about once a minute, or use factory run AS-123 for one
      issue immediately.
    """,
    "check" => """
    Usage: factory check AS-123 [--help]

    Purpose: Explain why one issue will or will not run.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "run" => """
    Usage: factory run AS-123 [--help]

    Purpose: Run one issue now. This is an immediate request for a specific
      issue and does not wait for the next automatic poll.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --help, -h (show this help; no factory action is taken).
    Note: Automatic pickup polls about once a minute while the service is
      resumed; factory run bypasses that wait for the named issue only.
    """,
    "runs" => """
    Usage: factory runs [--help]

    Purpose: List recent runs and their outcomes.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "show" => """
    Usage: factory show AS-123 [--help]

    Purpose: Show details and the next step for one run.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "logs" => """
    Usage: factory logs AS-123 [--help]

    Purpose: Show controller and worker logs for one run.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "publish" => """
    Usage: factory publish AS-123 [--message TEXT] [--evidence TEXT] [--help]

    Purpose: Review, commit, and open a draft PR for one finished run, or
      continue delivery where it stopped.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --message TEXT (commit message), --evidence TEXT (evidence for
      the PR), --help, -h (show this help; no factory action is taken).
    """,
    "quest" => """
    Usage: factory quest AS-123 --spec PATH [--help]
           factory quest AS-123 accept CRITERION --operator ID [--help]
           factory quest AS-123 review --operator ID [--help]
           factory quest AS-123 reopen --operator ID [--help]
           factory quest AS-123 revert --operator ID [--help]
           factory quest AS-123 sync [--help]

    Purpose: Attach an operator-authored quest spec to one selected run,
      record a human operator's acceptance of one required criterion, or
      record a human operator's acceptance of the candidate, or sync
      check/review/merge evidence from GitHub via the authenticated
      adapter. Workers cannot accept criteria; acceptance is recorded
      only as factory_host / human_operator evidence.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --spec PATH (quest spec JSON), --operator ID (explicit operator
      identity, for example operator:austin), --help, -h (show this help;
      no factory action is taken).
    Note: Re-running the same acceptance is reported as a duplicate, not
      a second acceptance.
    """,
    "retry" => """
    Usage: factory retry AS-123 [--help]

    Purpose: Allow one more attempt for an unpublished issue by returning
      it to Todo.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --help, -h (show this help; no factory action is taken).
    Note: A retried issue starts on a later automatic poll, not immediately.
      Use factory run AS-123 to start it now.
    """,
    "adopt" => """
    Usage: factory adopt AS-123 [--help]

    Purpose: Adopt an interrupted In Progress run in its preserved
      queue/runs workspace, or re-publish it from a surviving branch.
    Arguments: AS-123 (required issue identifier, like AS-123).
    Flags: --help, -h (show this help; no factory action is taken).
    Note: Adoption stays In Progress, re-acquires the exclusive claim,
      and writes a checkpoint before starting a new worker. Closed-PR
      runs with surviving branches are re-published without a worker.
      Live, dirty-against-moved-main, or delivery-started runs need an
      operator decision instead.
    """,
    "release" => """
    Usage: factory release [--stale-claim] [--help]

    Purpose: Clear a held queue so automatic pickup can resume.
    Arguments: none.
    Flags: --stale-claim (clear only a leftover claim from a stopped run),
      --help, -h (show this help; no factory action is taken).
    """,
    "pause" => """
    Usage: factory pause [--help]

    Purpose: Stop automatic pickup. A run in progress finishes.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "resume" => """
    Usage: factory resume [--help]

    Purpose: Start automatic pickup again; the next poll runs within a
      minute, then report a read-only reconciliation sweep for
      interrupted runs. This does not dispatch duplicate workers;
      use factory adopt AS-123 for an adoptable run.
    Arguments: none.
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "models" => """
    Usage: factory models [--help]
           factory models trial [NAME] [--help]

    Purpose: List models, cloud usage, and the local fallback.
    Arguments: none for factory models; NAME (optional reviewer name) for
      factory models trial.
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "models trial" => """
    Usage: factory models trial [NAME] [--help]

    Purpose: Qualify a reviewer by running the reviewer trial.
    Arguments: NAME (optional reviewer name).
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "inference" => """
    Usage: factory inference status [PROVIDER] [--help]
           factory inference check PROVIDER MODEL [--help]
           factory inference verify PROVIDER MODEL [--help]

    Purpose: Prepare and prove local inference from the trusted controller.
      status is read-only; check reports whether a model is loaded; verify
      cold-starts or reuses the model, probes a tool call, and releases
      the lease. Workers never prepare inference and keep shell networking
      disabled. PROVIDER is ollama or mtplx.
    Arguments: PROVIDER (ollama or mtplx), MODEL (installed model name).
    Flags: --help, -h (show this help; no factory action is taken).
    """,
    "help" => """
    Usage: factory help [command] [--help]

    Purpose: Show built-in help. With a command name, show that command's
      purpose, arguments, and flags.
    Arguments: command (optional, like status or run).
    Flags: --help, -h (show this help; no factory action is taken).
    Note: Help works when the service is stopped or credentials are absent,
      exits successfully, and performs no factory actions.
    """,
    "version" => """
    Usage: factory --version | factory -v | factory version [--help]

    Purpose: Print the full and short SHA of the revision this command is
      executing, and the active service release (and previous release, when
      recorded), stating whether they match.
    Arguments: none.
    Flags: --version, -v (print the version; no factory action is taken).
    Note: Version is local and side-effect-free. It needs no service,
      credentials, or network, and works when the service is stopped or not
      installed or FACTORY_HOME points at a checkout. The SHA is the
      version; there are no release tags or semver values. When no
      current.json is recorded, it reports that no active release is
      recorded.
    """
  }

  def context do
    state = FactoryOps.state_root()
    service = System.get_env("FACTORY_SERVICE_ROOT") || Path.join(state, "service")

    %{
      queue: Path.join(state, "queue"),
      service: service,
      home: Path.dirname(__DIR__),
      config: FactoryOps.read(Path.join(service, "service.json")) || %{},
      ask: &IO.gets/1
    }
  end

  def executing_sha(ctx) when is_map(ctx) do
    case ctx[:executing_sha] do
      sha when is_binary(sha) -> sha
      _ -> git_head(ctx[:home] || Path.dirname(__DIR__))
    end
  end

  defp git_head(home) do
    case System.cmd("git", ["-C", home, "rev-parse", "HEAD"], stderr_to_stdout: true) do
      {out, 0} ->
        sha = String.trim(out)
        if Regex.match?(~r/\A[0-9a-f]{40}\z/, sha), do: sha, else: nil

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  defp sha_text(sha) when is_binary(sha) and byte_size(sha) >= 8,
    do: "#{sha} (#{String.slice(sha, 0, 8)})"

  defp sha_text(_), do: "unknown"
  # --- Terminal styling (ADR 0011) ---
  # Pure Elixir ANSI styling in the spirit of Charm/Lipgloss: no new
  # dependency, no Go client. The controller still owns every operation.
  # Colour is enabled only on a TTY, with TERM != "dumb" and NO_COLOR
  # unset. `ctx[:color]` overrides the check for tests. Text labels are
  # always printed, so output still makes sense without colour.

  def styled?(env, tty?) when is_map(env) do
    tty? and not Map.has_key?(env, "NO_COLOR") and Map.get(env, "TERM") != "dumb"
  end

  def color_enabled?(ctx \\ %{}) do
    case Map.get(ctx, :color, :unset) do
      true -> true
      false -> false
      _ -> styled?(System.get_env(), tty?(:standard_io))
    end
  end

  defp tty?(:standard_io), do: fd_tty?("1")
  defp tty?(:standard_error), do: fd_tty?("2")

  defp fd_tty?(fd) do
    case System.cmd("test", ["-t", fd], stderr_to_stdout: true) do
      {_, 0} -> true
      _ -> false
    end
  rescue
    _ -> false
  end

  def paint(text, code, enabled \\ color_enabled?()) when is_binary(text) do
    if enabled and code, do: "\e[#{code}m#{text}\e[0m", else: text
  end

  def state_color(state) when is_binary(state) do
    down = String.downcase(state)

    cond do
      String.contains?(down, "fail") or String.contains?(down, "held") or
        String.contains?(down, "parked") or String.contains?(down, "cancel") ->
        "31"

      String.contains?(down, "ok") or String.contains?(down, "ready") or
        String.contains?(down, "pass") or String.contains?(down, "merged") or
        String.contains?(down, "in review") or String.contains?(down, "committed") ->
        "32"

      String.contains?(down, "running") or String.contains?(down, "in progress") or
        String.contains?(down, "deliver") or String.contains?(down, "waiting for ci") or
          String.contains?(down, "active") ->
        "36"

      String.contains?(down, "paused") or String.contains?(down, "deferred") or
        String.contains?(down, "warn") or String.contains?(down, "waiting") or
        String.contains?(down, "interrupted") or String.contains?(down, "unknown") ->
        "33"

      true ->
        nil
    end
  end

  def state_color(_), do: nil

  def colored_state(text, enabled \\ color_enabled?()) do
    paint(text, state_color(text), enabled)
  end

  def progress_bar(percent, width \\ 20)

  def progress_bar(percent, width) when is_number(percent) do
    clamped = percent |> max(0) |> min(100)
    filled = round(clamped / 100 * width)
    bar = String.duplicate("█", filled) <> String.duplicate("░", width - filled)
    "#{bar} #{round(clamped)}%"
  end

  def progress_bar(_, width), do: progress_bar(0, width)

  # Aligned plain-text table: headers bold when colour is on, state column
  # coloured by state_color/1. Column widths come from the longest cell.
  def aligned_table(rows, headers \\ ["ISSUE", "TITLE", "STATE"]) do
    cells =
      Enum.map(rows, fn row ->
        row |> Tuple.to_list() |> Enum.map(&to_string/1)
      end)

    widths =
      headers
      |> Enum.with_index()
      |> Enum.map(fn {header, i} ->
        Enum.map(cells, fn row -> String.length(Enum.at(row, i, "")) end)
        |> Enum.max(fn -> 0 end)
        |> max(String.length(header))
      end)

    enabled = color_enabled?()

    render = fn row ->
      row
      |> Enum.with_index()
      |> Enum.map_join("  ", fn {cell, i} ->
        padded = String.pad_trailing(cell, Enum.at(widths, i))
        if i == length(row) - 1, do: colored_state(cell, enabled), else: padded
      end)
    end

    header =
      headers
      |> Enum.with_index()
      |> Enum.map_join("  ", fn {h, i} -> String.pad_trailing(h, Enum.at(widths, i)) end)
      |> String.trim_trailing()

    lines = [paint(header, "1;36")]
    lines = lines ++ Enum.map(cells, fn row -> render.(row) end)
    Enum.join(lines, "\n") <> "\n"
  end

  def section_header(title, enabled \\ color_enabled?()) do
    paint("## #{title}", "1;36", enabled)
  end

  # Spinner on stderr, only when stderr is a TTY (so piped output stays
  # plain). Pass `false` to run without a spinner.
  def spin(tty?, label, fun) do
    if tty? do
      frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]
      parent = self()
      pid = spawn(fn -> spin_loop(parent, frames, label) end)

      try do
        fun.()
      after
        Process.exit(pid, :normal)
        Process.sleep(110)
        IO.write(:stderr, "\r\e[2K")
      end
    else
      fun.()
    end
  end

  defp spin_loop(parent, frames, label, index \\ 0) do
    if Process.alive?(parent) do
      IO.write(:stderr, "\r#{Enum.at(frames, rem(index, length(frames)))} #{label}")
      Process.sleep(100)
      spin_loop(parent, frames, label, index + 1)
    end
  end

  defp spinner?(enabled \\ color_enabled?()) do
    enabled and tty?(:standard_error)
  end

  defp print_table(rows, headers \\ ["ISSUE", "TITLE", "STATE"]) do
    IO.write(aligned_table(rows, headers))
  end

  defp usage_bar_line(name, value, enabled) do
    case Regex.run(~r/(\d+)% left/, value) do
      [_, pct] ->
        IO.puts(
          "#{paint(String.pad_trailing(name, 10), "36", enabled)} #{value}  #{progress_bar(String.to_integer(pct))}"
        )

      _ ->
        line(name, value)
    end
  end

  def main([], _ctx), do: IO.write(@help)

  def main([flag | rest], _ctx) when flag in ["help", "-h", "--help"] do
    case Enum.reject(rest, &(&1 in ["-h", "--help"])) do
      [] when flag == "help" and rest != [] -> IO.write(help_text(["help"]))
      [] -> IO.write(@help)
      topic -> IO.write(help_text(topic))
    end
  end

  def main([flag | rest], ctx) when flag in ["--version", "-v", "version"] do
    case rest do
      [] -> dispatch([flag], ctx)
      ["--help" | _] -> IO.write(help_text(["version"]))
      ["-h" | _] -> IO.write(help_text(["version"]))
      _ -> raise "Usage: factory #{flag} (takes no arguments)"
    end
  end

  def main(args, ctx) do
    Process.put(:factory_cli_color, color_enabled?(ctx))

    case help_topic(args) do
      {:ok, topic} -> IO.write(help_text(topic))
      {:unknown, topic} -> raise("Unknown command #{topic}.\n\n" <> @help)
      :none -> dispatch(args, ctx)
    end
  end

  defp help_topic([command, flag]) when flag in ["-h", "--help"] or flag == "help" do
    if command in @commands, do: {:ok, [command]}, else: {:unknown, command}
  end

  defp help_topic(["models", "trial", flag]) when flag in ["-h", "--help"] or flag == "help",
    do: {:ok, ["models", "trial"]}

  defp help_topic(["inference", flag]) when flag in ["-h", "--help"] or flag == "help",
    do: {:ok, ["inference"]}

  defp help_topic(["inference", _sub, flag]) when flag in ["-h", "--help"] or flag == "help",
    do: {:ok, ["inference"]}

  defp help_topic(["models", "trial", _name, flag])
       when flag in ["-h", "--help"] or flag == "help",
       do: {:ok, ["models", "trial"]}

  defp help_topic([command, _argument, flag])
       when flag in ["-h", "--help"] and command in ~w(check run show logs publish retry adopt) do
    {:ok, [command]}
  end

  defp help_topic(_args), do: :none

  defp help_text(topic)
       when topic in [
              ["status"],
              ["decisions"],
              ["doctor"],
              ["queue"],
              ["check"],
              ["run"],
              ["runs"],
              ["show"],
              ["logs"],
              ["publish"],
              ["retry"],
              ["adopt"],
              ["release"],
              ["pause"],
              ["resume"],
              ["models"],
              ["models", "trial"],
              ["inference"],
              ["version"],
              ["help"]
            ] do
    @command_help[Enum.join(topic, " ")]
  end

  defp help_text([topic | _]), do: raise("Unknown command #{topic}.\n\n" <> @help)

  def dispatch([flag], ctx) when flag in ["--version", "-v", "version"] do
    executing = executing_sha(ctx)
    current = FactoryOps.read(Path.join(ctx.service, "current.json")) || %{}
    active = current["sha"]

    IO.puts("Version: #{sha_text(executing)}")

    if is_binary(active) and active != "" do
      IO.puts("Service release: #{sha_text(active)}")
      previous = current["previous"]

      IO.puts(
        "Previous release: #{if is_binary(previous) and previous != "", do: sha_text(previous), else: "none recorded"}"
      )

      match =
        cond do
          is_nil(executing) -> "unknown (executing revision could not be determined)"
          executing == active -> "matches the active service release"
          true -> "does not match the active service release"
        end

      IO.puts("Match: #{match}")
    else
      IO.puts("Service release: no active release recorded (not installed)")
      IO.puts("Previous release: none recorded")
    end
  end

  def dispatch([flag, _extra | _], _ctx) when flag in ["--version", "-v", "version"] do
    raise "Usage: factory #{flag} (takes no arguments)"
  end

  def dispatch(["status"], ctx) do
    enabled = color_enabled?(ctx)
    status = FactoryOps.read(Path.join(ctx.service, "status.json")) || %{}
    current = FactoryOps.read(Path.join(ctx.service, "current.json")) || %{}
    held = held(ctx)
    running? = held && running?(held)
    runs = FactoryQueue.dispatches(ctx.queue)
    titles = titles(ctx, Enum.take(runs, 5) ++ List.wrap(held))
    named = &FactoryOps.named(&1, titles[&1])

    state =
      cond do
        running? -> "running #{named.(held["issue"])}"
        held -> "HELD on #{named.(held["issue"]) || "an unknown run"}"
        File.exists?(Path.join(ctx.service, "paused")) -> "paused"
        ctx.config == %{} -> "not installed"
        true -> status["phase"] || "unknown"
      end

    IO.puts(section_header("Service", enabled))
    line("Service", colored_state(state, enabled))

    if is_binary(current["sha"]) and current["sha"] != "",
      do: line("Release", sha_text(current["sha"]))

    if is_binary(current["previous"]) and current["previous"] != "",
      do: line("Previous", sha_text(current["previous"]))

    if status["time"], do: line("Last poll", when_text(status["time"]))
    if status["message"] && !held, do: line("Message", named.(status["message"]))

    case status["update"] do
      %{"result" => "failed"} = update ->
        line("Update", update["error"] || "failed")

      %{"result" => result} = update when is_binary(result) ->
        detail =
          cond do
            is_binary(update["target"]) -> " (target #{sha_text(update["target"])})"
            is_binary(update["error"]) -> ": #{update["error"]}"
            true -> ""
          end

        line("Update", result <> detail)

      _ ->
        :ok
    end

    if held && !running? do
      failure = failure_for(ctx, held["run"])
      if failure, do: line("Reason", failure["message"])
      line("Next", "factory show #{held["issue"]}, then factory release")
    end

    IO.puts(section_header("Usage", enabled))

    case usage_lines(ctx) do
      [] ->
        if d = FactoryQueue.deferral(ctx.queue),
          do: line("Hosted", "deferred until #{d["until_text"]} (usage limit)")

      lines ->
        for {name, value} <- lines, do: usage_bar_line(name, value, enabled)
    end

    IO.puts(section_header("Delivery", enabled))

    case runs do
      [latest | _] ->
        line("Latest", "#{named.(latest["issue"])} #{colored_state(label(latest), enabled)}")

      [] ->
        line("Latest", "no runs yet")
    end

    extra_status(ctx, titles)
    print_decisions(ctx, runs)
    reconcile_lines(ctx)
  end

  def dispatch(["doctor"], ctx) do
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
        queue_check(ctx),
        usage_check(ctx, "codex")
      ] ++
        for(
          tool <- ~w(codex node npm git gh),
          do: {"#{tool} installed", fn -> !!System.find_executable(tool) end}
        ) ++
        extra_checks(ctx)

    report(checks)
  end

  def dispatch(["queue"], ctx) do
    enabled = color_enabled?(ctx)
    creds!(ctx)
    rows = FactoryQueue.discover!()
    preview = FactoryQueue.preview(ctx.queue, rows)
    if preview.busy, do: IO.puts("The queue is busy or held. See: factory status")

    if match?(%{grok: %{}}, try_load(model_opts(ctx)[:path])) do
      IO.puts(section_header("Usage", enabled))
      for {name, value} <- usage_lines(ctx), do: usage_bar_line(name, value, enabled)
    end

    IO.puts(section_header("Queue", enabled))

    for row <- rows, row["state"] == "In Progress" do
      IO.puts(
        "  In Progress (automatic pickup only dispatches Todo): #{FactoryOps.named(row["issue"], row["title"])}"
      )
    end

    reconcile_lines(ctx)

    titles = Map.new(rows, &{&1["issue"], &1["title"]})

    skipped_rows =
      for %{issue: issue, reasons: reasons} <- preview.skipped,
          not Enum.any?(reasons, &(&1 =~ "opt-in label")),
          "Issue must be in Todo." not in reasons do
        {%{"issue" => issue, "title" => titles[issue]}, Enum.join(reasons, " ")}
      end

    table_rows =
      Enum.filter(
        [if(preview.candidate, do: {preview.candidate, "next to run"}, else: nil)] ++ skipped_rows,
        & &1
      )

    if table_rows == [] do
      IO.puts("Nothing is ready to run.")
    else
      print_table(
        Enum.map(table_rows, fn {row, state} ->
          {row["issue"], FactoryOps.title(row["title"], 60) || "", state}
        end)
      )

      if preview.candidate,
        do:
          IO.puts(
            "Next: #{FactoryOps.named(preview.candidate["issue"], preview.candidate["title"])}#{model_note(preview.candidate)}"
          )
    end

    :ok
  end

  def dispatch(["check", issue], ctx) do
    [found] = FactoryModels.annotate([lookup!(ctx, issue)], model_opts(ctx))
    IO.puts("#{found["issue"]}  #{found["title"]}  [#{found["state"]}]")

    case route(ctx, found) do
      {:ok, row} -> IO.puts("Ready to run#{String.trim_trailing(model_note(row), ".")}.")
      {:error, reasons} -> Enum.each(reasons, &IO.puts("  - #{&1}"))
    end

    :ok
  end

  def dispatch(["run", issue], ctx), do: run(ctx, issue, true)

  def dispatch(["runs"], ctx) do
    case FactoryQueue.dispatches(ctx.queue) do
      [] ->
        IO.puts("No runs yet.")

      runs ->
        titles = titles(ctx, runs)

        print_table(
          for run <- runs,
              do:
                {run["issue"], FactoryOps.title(titles[run["issue"]], 60) || "",
                 "#{when_text(run["started_at"])}  #{label(run)}"}
        )
    end

    :ok
  end

  def dispatch(["decisions"], ctx) do
    print_decisions(ctx, FactoryQueue.dispatches(ctx.queue), true)
    :ok
  end

  def dispatch(["show", issue], ctx) do
    run = find!(ctx, issue)
    dir = run["run"]
    state = FactoryOps.read(Path.join(dir, "run.json")) || %{}
    report = FactoryOps.read(Path.join(dir, "report.json"))
    line("Issue", "#{issue}  #{label(run)}")
    if title = titles(ctx, [run])[issue], do: line("Title", title)
    line("Started", when_text(run["started_at"]))
    line("Folder", dir)
    if state["workspace"], do: line("Workspace", state["workspace"])
    if state["harness"], do: line("Harness", FactoryUsage.name(state["harness"]))
    if state["model"], do: line("Model", state["model"])

    decision = decision_request(run)
    if decision, do: print_decision_section(ctx, decision)

    if move = state["fallback"] do
      line("Fallback", move["reason"])
      if move["previous_run"], do: line("Earlier", move["previous_run"])
    end

    if failure = failure_for(ctx, dir) do
      line("Failure", failure["message"])

      if failure["reason"] not in [failure["message"], "No reason was recorded."],
        do: line("Detail", failure["reason"])
    end

    if report do
      # A blocked decision section above already shows the question and remedy.
      if !decision || decision.kind != "blocked", do: line("Summary", report["summary"])
      line("Tests", report["tests"])

      if !decision || decision.kind != "blocked" do
        if report["improvement"] != "none", do: line("Improve", report["improvement"])
      end
    end

    review = FactoryOps.read(Path.join(dir, "operator-review.json")) || %{}

    for p <- review["proposals"] || [] do
      line("Note", "#{p["observation"]} -> #{p["remedy"]}")
    end

    if commit = FactoryOps.read(Path.join(dir, "commit.json")),
      do: line("Commit", commit["commit"])

    case FactoryOps.read(Path.join(dir, "repairs.json")) do
      %{"commits" => repairs} when is_list(repairs) ->
        for repair <- repairs, do: line("Repair", repair)

      _ ->
        :ok
    end

    if ledger = FactoryOps.read(Path.join(dir, "independent-review.json")) do
      last = List.last(ledger["rounds"] || []) || %{}

      if ledger["reviewer"] do
        via = if ledger["harness"] == "grok", do: " (Grok)", else: ""
        line("Reviewer", ledger["reviewer"] <> via)
      end

      if move = ledger["fallback"], do: line("Fallback", move["reason"])

      line(
        "Review",
        "#{last["decision"] || "in progress"} #{get_in(last, ["report", "summary"]) || last["intervention"]}"
      )
    end

    extra_show(dir)
  end

  def dispatch(["logs", issue], ctx) do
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

    lines =
      if state["harness"] == "grok" do
        FactoryOps.grok_lines(dir)
      else
        home
        |> FactoryOps.session_file(session)
        |> FactoryOps.session_events()
        |> Enum.flat_map(&worker_line/1)
      end

    worker =
      lines
      |> Enum.take(-40)
      |> Enum.join("\n")

    section("Worker", worker)
    if controller == "" and symphony_text == "" and worker == "", do: IO.puts("No logs yet.")
    :ok
  end

  def dispatch([mode], ctx) when mode in ["pause", "resume"] do
    unless File.dir?(ctx.service), do: raise("The service is not installed.")
    flag = Path.join(ctx.service, "paused")

    if mode == "pause" do
      File.write!(flag, "")
      IO.puts("Paused. A run in progress will finish.")
    else
      File.rm(flag)
      IO.puts("Resumed. The next poll is within a minute.")
      IO.puts("Reconciliation sweep (report only; no workers started):")
      reconcile_lines(ctx)
    end
  end

  def dispatch(["release" | flags], ctx) when flags in [[], ["--stale-claim"]] do
    name = FactoryOps.named((held(ctx) || %{})["issue"], (held(ctx) || %{})["title"])
    {issue, archive} = FactoryQueue.release!(ctx.queue, stale_claim: flags != [])
    IO.puts("Released the hold on #{name || issue}. Archived at #{archive}")
    IO.puts("To try again: factory retry #{issue}")
  end

  def dispatch(["retry", issue], ctx) do
    creds!(ctx)
    runs = Enum.filter(FactoryQueue.dispatches(ctx.queue), &(&1["issue"] == issue))
    FactoryQueue.retry!(ctx.queue, valid!(issue))
    name = FactoryOps.named(issue, titles(ctx, runs)[issue])
    IO.puts("#{name} is back in Todo and will run on a later poll.")
  end

  def dispatch(["adopt", issue], ctx) do
    valid!(issue)
    creds!(ctx)

    case preflight(["--adoption", issue]) do
      {out, 0} ->
        snapshot = JSON.decode!(out)

        case FactoryQueue.sweep(ctx.queue, issue: snapshot) do
          [%{"classification" => "republish"} | _] ->
            {:republished, name, _run, _record} =
              FactoryQueue.republish!(ctx.queue, issue, issue: snapshot)

            IO.puts(
              "#{name} re-published from its surviving branch or recorded commit; no fresh worker was started."
            )

          _ ->
            row = %{
              "id" => snapshot["id"],
              "issue" => issue,
              "reasons" => [],
              "labels" =>
                Enum.filter(snapshot["labels"] || [], &String.starts_with?(&1, "model-"))
            }

            upstream = ctx.config["symphony"] || raise("service.json has no symphony path")

            {:adopted, name, _run, _checkpoint} =
              FactoryQueue.adopt!(ctx.queue, issue, issue: snapshot, row: row, upstream: upstream)

            IO.puts(
              "#{name} adopted in its preserved workspace and handed a checkpoint to a new worker."
            )
        end

      {out, _} ->
        raise String.trim(out)
    end
  end

  def dispatch(["quest", issue | rest], ctx) do
    run = find!(ctx, issue)

    case rest do
      ["--spec", path] ->
        state = FactoryQuestRecord.attach!(run["run"], path)

        IO.puts(
          "Quest attached for #{issue}: #{state["quest"]["outcome"]["id"]} (#{state["quest"]["status"]})"
        )

      ["sync"] ->
        {:ok, quest, results} = FactoryQuestAdapter.sync!(run["run"])

        for {kind, {:ok, _state, effect}} <- results, do: IO.puts("#{kind}: #{effect}")

        IO.puts(
          "Quest for #{issue} is #{quest["status"]} (missing: #{Enum.join(quest["missing"], ", ")})"
        )

      [decision | flags] when decision in ["reopen", "revert"] ->
        case OptionParser.parse(flags, strict: [operator: :string]) do
          {[operator: operator], [], []} ->
            case FactoryQuestRecord.correction!(run["run"], decision <> "d", operator) do
              {:ok, state, effect} ->
                IO.puts(
                  "Quest for #{issue}: #{decision}d (#{effect}); quest is #{state["quest"]["status"]}"
                )

              {:error, reason} ->
                raise "Cannot record quest correction for #{issue}: #{reason}"
            end

          _ ->
            raise "Usage: factory quest AS-123 #{decision} --operator ID"
        end

      ["review" | flags] ->
        case OptionParser.parse(flags, strict: [operator: :string]) do
          {[operator: operator], [], []} ->
            case FactoryQuestRecord.review!(run["run"], operator) do
              {:ok, state, effect} ->
                IO.puts("Review for #{issue}: #{effect}; quest is #{state["quest"]["status"]}")

              {:error, reason} ->
                raise "Cannot record review for #{issue}: #{reason}"
            end

          _ ->
            raise "Usage: factory quest AS-123 review --operator ID"
        end

      ["accept", criterion | flags] ->
        case OptionParser.parse(flags, strict: [operator: :string]) do
          {[operator: operator], [], []} ->
            case FactoryQuestRecord.accept_criterion!(run["run"], criterion, operator) do
              {:ok, state, effect} ->
                IO.puts(
                  "Criterion #{criterion} for #{issue}: #{effect}; quest is #{state["quest"]["status"]}"
                )

              {:error, reason} ->
                raise "Cannot record criterion for #{issue}: #{reason}"
            end

          _ ->
            raise "Usage: factory quest AS-123 accept CRITERION --operator ID"
        end

      _ ->
        raise "Usage: factory quest AS-123 --spec PATH | factory quest AS-123 accept CRITERION --operator ID | factory quest AS-123 review --operator ID | factory quest AS-123 reopen|revert --operator ID | factory quest AS-123 sync"
    end
  end

  def dispatch(["publish", issue | rest], ctx) do
    opts =
      case OptionParser.parse(rest, strict: [message: :string, evidence: :string]) do
        {opts, [], []} -> opts
        _ -> raise "Usage: factory publish AS-123 [--message 'fix: ...'] [--evidence '...']"
      end

    creds!(ctx)
    run = find!(ctx, issue)
    publish(ctx, run, opts)
  end

  def dispatch(["models"], ctx) do
    opts = model_opts(ctx)
    %{models: models} = config = FactoryModels.load!(opts[:path])
    available = if models != %{}, do: FactoryModels.installed(opts[:get]) || %{}

    IO.puts(
      "No model label: #{FactoryModels.harness_text(config, config.default)}#{effort_note(config, config.default)}"
    )

    if config.grok do
      for h <- FactoryModels.harnesses(config),
          do:
            IO.puts(
              "model-#{h}: #{FactoryModels.harness_text(config, h)}#{effort_note(config, h)}"
            )
    end

    for {label, %{"model" => model} = entry} <- Enum.sort(models) do
      note = if Map.has_key?(available, model), do: "available", else: "UNAVAILABLE"
      IO.puts("#{label}: #{model} (#{note}, effort #{FactoryModels.local_effort(entry)})")
    end

    if models == %{}, do: IO.puts("No local models in #{opts[:path]}")
    for {name, value} <- usage_lines(ctx), do: IO.puts("#{name}: #{value}")

    IO.puts(
      "Reviewer: #{reviewer_text(FactoryDeliver.choose(ctx.queue, nil, opts).reviewer)} (effort low)"
    )
  end

  def dispatch(["models", "trial" | name], ctx) when length(name) <= 1 do
    IO.puts("Running the reviewer trial. This can take several minutes.")
    opts = Keyword.put(model_opts(ctx), :name, List.first(name))
    %{"model" => model} = FactoryModels.trial!(opts)
    IO.puts("#{model} passed and can review delivered runs.")
  end

  def dispatch(["inference", "status" | providers], ctx) when length(providers) <= 1 do
    opts = inference_opts(ctx)
    names = providers |> List.first() |> then(&((&1 && [&1]) || FactoryInference.providers()))

    for provider <- names do
      case FactoryInference.discover(provider, opts) do
        {:ok, %{endpoint: endpoint, models: models}} ->
          IO.puts("#{provider} #{endpoint}: ok")
          for model <- models, do: IO.puts("  #{model["id"]} loaded=#{inspect(model["loaded"])}")

        {:error, error} ->
          IO.puts("#{provider}: unavailable (#{inspect(error)})")
      end
    end
  end

  def dispatch(["inference", "check", provider, model], ctx) do
    case FactoryInference.ready(provider, model, inference_opts(ctx)) do
      {:ok, _} -> IO.puts("#{provider} #{model}: loaded")
      {:error, error} -> raise "#{provider} #{model}: #{inspect(error)}"
    end
  end

  def dispatch(["inference", "verify", provider, model], ctx) do
    report = FactoryInference.verify(provider, model, inference_opts(ctx))

    for step <- report["steps"],
        do: IO.puts("#{if step["ok"], do: "ok  ", else: "FAIL"}  #{step["name"]}")

    IO.puts("observed: #{inspect(report["observed_model"])}")
    unless report["passed"], do: raise("Inference verify failed for #{provider} #{model}")
    IO.puts("#{provider} #{model}: passed")
  end

  def dispatch(["inference" | _], _ctx),
    do: raise("Usage: factory inference status|check|verify ...\n\n" <> @help)

  def dispatch(_, _ctx), do: raise("Unknown command.\n\n" <> @help)

  # A check passes with true or warns with :warn. Only failures fail the command.
  def report(checks) do
    failed =
      Enum.count(checks, fn {name, check} ->
        result =
          try do
            check.()
          rescue
            _ -> false
          end

        {mark, code} =
          case result do
            true -> {"ok  ", "32"}
            :warn -> {"WARN", "33"}
            _ -> {"FAIL", "31"}
          end

        IO.puts("#{paint(mark, code, Process.get(:factory_cli_color, false))}  #{name}")
        mark == "FAIL"
      end)

    if failed > 0, do: raise("#{failed} check(s) failed")
    :ok
  end

  def queue_check(ctx) do
    held = held(ctx)

    if held && running?(held),
      do:
        {"Queue is running #{FactoryOps.named(held["issue"], titles(ctx, [held])[held["issue"]])}",
         fn -> true end},
      else: {"Queue is clear", fn -> is_nil(held) end}
  end

  # Exhausted usage clears by itself, so it is a warning.
  def usage_check(ctx, harness) do
    opts = model_opts(ctx)
    config = try_load(opts[:path]) || %{fallback: nil, cutoffs: %{}}
    # Without a fallback the queue ignores the Codex cutoff, so only look.
    record? = harness != "codex" or is_binary(config.fallback)
    opts = Keyword.merge(opts, cutoffs: config.cutoffs, record: record?)
    answer = FactoryUsage.observe(ctx.queue, harness, opts)
    text = "#{FactoryUsage.name(harness)} usage: #{FactoryUsage.describe(answer)}"
    {text, fn -> FactoryUsage.available?(answer) or :warn end}
  end

  defp run(ctx, issue, again?) do
    for h <- FactoryUsage.harnesses(), do: Process.delete({:usage, h})
    [found] = FactoryModels.annotate([lookup!(ctx, issue)], model_opts(ctx))
    name = FactoryOps.named(issue, found["title"])

    found =
      case route(ctx, found) do
        {:ok, row} -> row
        {:error, reasons} -> raise "#{name} cannot run: #{Enum.join(reasons, " ")}"
      end

    IO.puts(
      "Running #{name}#{String.trim_trailing(model_note(found), ".")}. Follow along with: factory logs #{issue}"
    )

    result =
      spin(spinner?(), "Running #{issue}...", fn ->
        FactoryQueue.run_once!(
          ctx.queue,
          ctx.config["symphony"] || raise("service.json has no symphony path"),
          fn -> Enum.filter(FactoryQueue.discover!(), &(&1["issue"] == issue)) end,
          &FactoryQueue.launch!/1,
          hooks(ctx)
        )
      end)

    case result do
      :idle ->
        raise "#{issue} is no longer eligible."

      {:ready_for_review, _, run} ->
        if FactoryDeliver.active?(FactoryDeliver.read(run)),
          do: drive(ctx, run, issue),
          else: IO.puts("#{name} finished. Next: factory publish #{issue}")

      {:blocked, _, run} ->
        report = FactoryOps.read(Path.join(run, "report.json")) || %{}

        if is_binary(report["summary"]) and report["summary"] != "" do
          IO.puts("#{name} is parked. #{report["summary"]}")

          if is_binary(report["improvement"]) and report["improvement"] not in ["", "none"] do
            IO.puts("Remedy: #{report["improvement"]}")
          end
        else
          IO.puts("#{name} is parked.")
        end

        IO.puts("See: factory show #{issue}")

      {:deferred, _, dir} ->
        if again? and FactoryQueue.handoff(ctx.queue, found["id"]) do
          IO.puts("Usage limit reached. The partial attempt stays in #{dir}.")
          run(ctx, issue, false)
        else
          IO.puts("Usage limit reached. #{name} will retry later.")
        end

      {_, _, _} ->
        raise "Queue held on #{name}. See: factory show #{issue}"
    end
  end

  # --- Publishing ---

  defp publish(ctx, %{"run" => dir, "issue" => issue}, opts) do
    if FactoryDeliver.active?(FactoryDeliver.read(dir)) do
      confirm!(ctx, "#{issue} is being delivered automatically. Continue that here now?")
      drive(ctx, dir, issue)
    else
      publish_manually(ctx, dir, issue, opts)
    end
  end

  defp publish_manually(ctx, dir, issue, opts) do
    {state, report} = FactoryRun.validate_run!(dir)

    unless File.exists?(Path.join(dir, "commit.json")) do
      {diff, digest} = FactoryRun.snapshot!(dir)
      IO.puts(changed_files(diff))
      IO.puts(diff)
      line("Summary", report["summary"])
      line("Tests", "worker reported: " <> report["tests"])
      message = opts[:message] || default_message(diff, issue, title(state))
      confirm!(ctx, "Run checks and commit as \"#{message}\"?")

      spin(spinner?(), "Committing #{issue}...", fn ->
        FactoryRun.commit!(dir, digest, message)
      end)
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

        url =
          spin(spinner?(), "Opening draft PR...", fn ->
            FactoryPublish.publish!(plan, approval)
          end)

        IO.puts("Draft PR: #{url}")
        after_publish(ctx, dir, issue, url, plan, approval)

      url ->
        IO.puts("PR: #{url}")
        after_publish(ctx, dir, issue, url, plan, approval)
    end
  end

  defp after_publish(ctx, dir, issue, url, plan, approval) do
    if not File.exists?(Path.join(dir, "independent-review.json")) and
         yes?(
           ctx,
           "Wait for CI, review and repair up to 3 rounds, file leftover findings, and mark the PR ready if it passes?"
         ) do
      FactoryDeliver.adopt!(dir, issue, url)
      drive(ctx, dir, issue)
    else
      FactoryRun.sync_review!(dir, plan, 0, approval)
    end
  end

  # Advance one delivery in the foreground.
  defp drive(ctx, dir, issue, shown \\ nil) do
    FactoryDeliver.tick(ctx.queue)
    d = FactoryDeliver.read(dir)
    if d["step"] != shown, do: IO.puts("#{issue}: #{delivery_label(d)}")

    cond do
      FactoryDeliver.active?(d) ->
        if d["step"] == shown,
          do: spin(spinner?(), "#{issue}: #{delivery_label(d)}", fn -> Process.sleep(15_000) end)

        drive(ctx, dir, issue, d["step"])

      d["step"] == "done" ->
        IO.puts("Ready for your review: #{d["pr"]}")
        if d["followup_url"], do: IO.puts("Remaining findings: #{d["followup_url"]}")

      true ->
        raise "#{issue} is parked: #{d["reason"]}. See: factory show #{issue}"
    end
  end

  defp delivery_label(%{"step" => "done"}), do: "in review"
  defp delivery_label(%{"step" => "parked"}), do: "parked"

  defp delivery_label(%{"step" => step} = d) do
    round =
      if is_integer(d["repairs"]) and step in ~w(fix push ci review post),
        do: ", round #{d["repairs"] + 1} of 3",
        else: ""

    "delivering (" <>
      Map.get(
        %{
          "screen" => "screening",
          "commit" => "committing",
          "publish" => "opening PR",
          "ci" => "waiting for CI",
          "review" => "reviewing",
          "post" => "posting review",
          "repair" => "repairing",
          "fix" => "committing repair",
          "push" => "pushing repair",
          "followup" => "filing follow-up",
          "promote" => "promoting PR"
        },
        step,
        step
      ) <> round <> ")"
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

  # Titles by issue. Runs recorded before titles were kept are looked up once.
  defp titles(ctx, runs) do
    cache = Path.join(ctx.queue, "titles.json")

    cached =
      case FactoryOps.read(cache) do
        %{} = map -> map
        _ -> %{}
      end

    known =
      for %{"issue" => issue, "title" => title} <- runs,
          title = FactoryOps.title(title),
          into: cached,
          do: {issue, title}

    missing =
      for %{"issue" => issue, "issue_id" => id} <- runs,
          is_binary(id) and not Map.has_key?(known, issue),
          uniq: true,
          do: id

    found = if missing == [], do: %{}, else: fetch_titles(ctx, Enum.take(missing, 100))

    found =
      for {issue, title} <- found, title = FactoryOps.title(title), into: %{}, do: {issue, title}

    if found != %{} do
      try do
        FactoryOps.write!(cache, Map.merge(cached, found))
      rescue
        _ -> :ok
      end
    end

    Map.merge(known, found)
  end

  defp fetch_titles(%{titles: fetch}, ids), do: fetch.(ids)

  defp fetch_titles(ctx, ids) do
    with file when is_binary(file) <- ctx.config["key_file"],
         {:ok, key} <- File.read(file),
         {out, 0} <-
           System.cmd("node", [Path.join(__DIR__, "factory-preflight.mjs"), "--titles" | ids],
             stderr_to_stdout: true,
             env: [{"LINEAR_API_KEY", String.trim(key)}]
           ),
         {:ok, %{} = found} <- JSON.decode(out) do
      found
    else
      _ -> %{}
    end
  rescue
    _ -> %{}
  end

  defdelegate default_message(diff, issue, title), to: FactoryOps, as: :commit_message

  defp confirm!(ctx, question), do: unless(yes?(ctx, question), do: raise("Cancelled."))

  defp yes?(ctx, question) do
    case ctx.ask.("#{question} [y/N] ") do
      answer when is_binary(answer) -> String.downcase(String.trim(answer)) in ["y", "yes"]
      _ -> false
    end
  end

  # --- Extension points ---

  defp hooks(_ctx), do: FactoryQueue.live_hooks()

  defp model_opts(ctx),
    do:
      Keyword.merge(
        [
          path: FactoryModels.path(),
          get: &FactoryModels.http/2,
          state: Path.dirname(ctx.queue),
          read: &cached_usage/1
        ],
        Map.get(ctx, :models, [])
      )

  defp inference_opts(ctx) do
    opts = model_opts(ctx)
    config = try_load(opts[:path]) || %{inference: %{}}

    Keyword.merge(opts,
      inference: Map.get(config, :inference, %{}),
      transport: opts[:transport] || (&FactoryInference.http/4)
    )
  end

  # One command reads each harness's usage once.
  defp cached_usage(harness) do
    key = {:usage, harness}

    Process.get(key) ||
      tap(FactoryUsage.live_read(harness), &Process.put(key, &1))
  end

  defp reviewer_text(:hosted), do: "hosted Codex"
  defp reviewer_text({:codex, model}), do: "hosted Codex (#{model})"
  defp reviewer_text({:grok, model}), do: "Grok (#{model})"
  defp reviewer_text({:local, model}), do: model
  defp reviewer_text({:wait, reason}), do: "waiting. #{reason}"

  # Cloud usage and the fallback that covers it. Empty without a fallback or Grok.
  defp usage_lines(ctx) do
    opts = model_opts(ctx)

    case try_load(opts[:path]) do
      %{fallback: label, cutoffs: cutoffs, grok: grok} = config
      when is_binary(label) or is_map(grok) ->
        answers =
          for h <- FactoryModels.harnesses(config),
              do: FactoryUsage.observe(ctx.queue, h, Keyword.put(opts, :cutoffs, cutoffs))

        usage =
          for a <- answers, do: {FactoryUsage.short(a["harness"]), FactoryUsage.describe(a)}

        cover =
          if label do
            model = FactoryModels.fallback_model(config)
            out = Enum.reject(answers, &FactoryUsage.available?/1)

            text =
              case {out, FactoryModels.fallback(config, opts)} do
                {_, {:skip, why}} ->
                  "unavailable. #{why}"

                {[], _} ->
                  "#{model} (standby)"

                {_, _} ->
                  "#{model} covers #{Enum.map_join(out, ", ", &FactoryUsage.name(&1["harness"]))}"
              end

            [{"Fallback", text}]
          else
            []
          end

        setup =
          if grok,
            do: [
              {"Default", FactoryModels.harness_text(config, config.default)},
              {"Login", FactoryModels.grok_login(opts) || "Grok subscription signed in"}
            ],
            else: codex_default(config)

        setup ++ usage ++ cover

      config ->
        codex_default(config)
    end
  end

  defp codex_default(%{codex: %{"model" => _}} = config),
    do: [{"Default", FactoryModels.harness_text(config, "codex")}]

  defp codex_default(_config), do: []

  defp extra_status(ctx, titles) do
    line("Delivery", if(ctx.config["auto_deliver"] == true, do: "automatic", else: "manual"))

    if match?(%{"ok" => false}, FactoryOps.read(Path.join(ctx.service, "delivery-status.json"))) and
         ctx.config["auto_deliver"] == true,
       do:
         line(
           "Problem",
           String.trim(FactoryOps.read(Path.join(ctx.service, "delivery-status.json"))["output"])
         )

    opts = model_opts(ctx)

    if FactoryModels.configured?(opts[:path]) do
      reviewer = FactoryDeliver.choose(ctx.queue, nil, opts).reviewer
      if reviewer != :hosted, do: line("Reviewer", reviewer_text(reviewer))
    end

    for {_, d} <- Enum.take(FactoryDeliver.all(ctx.queue), 5),
        d["step"] not in ["done", "parked"] do
      state = String.trim("#{delivery_label(d)} #{d["reason"]}")
      title = titles[d["issue"]]
      line(d["issue"], if(title, do: "#{title}: #{state}", else: state))
    end

    :ok
  end

  # --- Operator decisions ---

  # Every dispatch still awaiting operator input, oldest first. A run is
  # awaiting input when its worker blocked, unattended delivery parked
  # it, or the launch failed and needs attention. Pure file reads: no
  # sweep, network, or mutation, so status and decisions stay read-only.
  def decision_requests(runs) when is_list(runs) do
    runs
    |> Enum.map(&decision_request/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sort_by(& &1.started_at, :asc)
  end

  def decision_requests(_), do: []

  def decision_request(%{"run" => dir, "issue" => issue} = run) do
    if File.exists?(Path.join(dir, "cleanup.done")) do
      nil
    else
      case FactoryDeliver.read(dir) do
        %{"step" => "parked"} = delivery ->
          {problem, remedy, next} = parked_decision(delivery, dir, issue)

          %{
            issue: issue,
            run: dir,
            started_at: run["started_at"] || "",
            kind: "parked",
            problem: problem,
            remedy: remedy,
            next: next
          }

        _ ->
          cond do
            run["status"] == "blocked" ->
              {question, remedy} = blocked_decision(dir)

              %{
                issue: issue,
                run: dir,
                started_at: run["started_at"] || "",
                kind: "blocked",
                problem: question,
                remedy: remedy,
                next: "factory show #{issue}"
              }

            run["status"] == "needs_attention" ->
              failure =
                run["failure"] || FactoryOps.read(Path.join(dir, "failure.json")) || %{}

              problem =
                one_line(failure["message"] || failure["reason"], "No reason was recorded.")

              remedy =
                if is_binary(failure["reason"]) and failure["reason"] != failure["message"],
                  do: one_line(failure["reason"], "No remedy recorded."),
                  else: "No remedy recorded."

              %{
                issue: issue,
                run: dir,
                started_at: run["started_at"] || "",
                kind: "needs_attention",
                problem: problem,
                remedy: remedy,
                next: "factory show #{issue}"
              }

            true ->
              nil
          end
      end
    end
  end

  def decision_request(_), do: nil

  defp blocked_decision(dir) do
    report = blocked_report(dir)
    question = one_line(report["summary"], "Worker needs input.")

    remedy =
      cond do
        is_binary(report["improvement"]) and report["improvement"] not in ["", "none"] ->
          one_line(report["improvement"], "No remedy recorded.")

        true ->
          case proposal_remedy(dir) do
            nil -> "No remedy recorded."
            remedy -> remedy
          end
      end

    {question, remedy}
  end

  defp blocked_report(dir) do
    case FactoryOps.read(Path.join(dir, "report.json")) do
      %{} = report -> report
      _ -> workspace_report(dir)
    end
  end

  defp workspace_report(dir) do
    state = FactoryOps.read(Path.join(dir, "run.json")) || %{}

    case state["workspace"] do
      workspace when is_binary(workspace) ->
        FactoryOps.read(Path.join(workspace, ".factory-worker-report.json")) || %{}

      _ ->
        %{}
    end
  end

  defp proposal_remedy(dir) do
    review = FactoryOps.read(Path.join(dir, "operator-review.json")) || %{}

    Enum.find_value(review["proposals"] || [], fn proposal ->
      case one_line(proposal["remedy"]) do
        nil -> nil
        remedy -> remedy
      end
    end)
  end

  defp parked_decision(delivery, dir, issue) do
    problem = one_line(delivery["reason"], "Delivery parked.")

    cond do
      Path.wildcard(Path.join(dir, "repairs/*/work/.controller-lock")) != [] ->
        {problem,
         "Confirm the repair worker stopped, then clear its claim following docs/FACTORY-SERVICE.md.",
         "factory show #{issue}"}

      delivery["pr"] && File.exists?(Path.join(dir, "independent-review.json")) ->
        {problem, "Fix or close the PR on GitHub.", "factory show #{issue}"}

      delivery["pr"] ->
        {problem, "Try review again with factory publish, or close the PR on GitHub.",
         "factory publish #{issue}"}

      true ->
        {problem, "Continue delivery with factory publish, or start fresh with factory retry.",
         "factory publish #{issue}"}
    end
  end

  defp one_line(text, fallback \\ nil)

  defp one_line(text, fallback) when is_binary(text) do
    FactoryOps.title(text, 200) || fallback
  end

  defp one_line(_, fallback), do: fallback

  defp print_decisions(ctx, runs, detailed \\ false) do
    enabled = color_enabled?(ctx)
    decisions = decision_requests(runs)

    IO.puts(section_header("Decisions", enabled))

    case decisions do
      [] ->
        IO.puts("No runs are waiting for your decision.")

      _ ->
        for decision <- decisions do
          print_decision_block(decision, ctx, detailed)
        end
    end

    :ok
  end

  defp print_decision_block(decision, ctx, detailed) do
    label =
      case decision.kind do
        "blocked" -> "blocked (worker needs input)"
        "parked" -> "parked"
        _ -> "needs attention"
      end

    heading =
      if decision.started_at in [nil, ""],
        do: "#{decision.issue} (#{label})",
        else: "#{decision.issue} (#{label}) - started #{when_text(decision.started_at)}"

    IO.puts("  #{heading}")

    IO.puts(
      "    #{if decision.kind == "blocked", do: "Question", else: "Problem"}: #{decision.problem}"
    )

    IO.puts("    Remedy: #{decision.remedy}")
    IO.puts("    Next: #{decision.next}")

    if detailed, do: print_decision_options(decision, ctx)
  end

  defp print_decision_section(ctx, decision) do
    IO.puts(section_header("Decision needed", color_enabled?(ctx)))

    IO.puts(
      "  #{if decision.kind == "blocked", do: "Question", else: "Problem"}: #{decision.problem}"
    )

    IO.puts("  Remedy: #{decision.remedy}")
    IO.puts("  Next: #{decision.next}")
    print_decision_options(decision, ctx)
  end

  defp print_decision_options(decision, ctx) do
    issue = decision.issue

    options =
      case decision.kind do
        "blocked" ->
          [
            {"factory adopt #{issue}",
             "adopt the preserved workspace and hand a checkpoint to a new worker (stays In Progress; only when the sweep classifies the run adoptable)"},
            {"factory retry #{issue}",
             "return the issue to Todo for a fresh attempt on a later poll; the current attempt is retired"},
            {"factory publish #{issue}",
             "review, commit, and open a draft PR; only works once the blocker is resolved and the preserved work is reviewable"}
          ]

        "parked" ->
          if decision.next == "factory publish #{issue}" do
            [
              {"factory publish #{issue}", "continue delivery where it stopped"},
              {"factory retry #{issue}",
               "return the issue to Todo for a fresh attempt (unpublished runs only)"},
              {"factory show #{issue}", "re-check the parked reason and delivery state"}
            ]
          else
            [
              {"factory show #{issue}", "re-check the parked reason and delivery state"},
              {"factory publish #{issue}",
               "continue delivery where it stopped (unpublished runs only)"},
              {"factory retry #{issue}",
               "return the issue to Todo for a fresh attempt (unpublished runs only)"}
            ]
          end

        _ ->
          base = [
            {"factory adopt #{issue}",
             "adopt the preserved workspace and hand a checkpoint to a new worker (stays In Progress; only when the sweep classifies the run adoptable)"},
            {"factory retry #{issue}",
             "return the issue to Todo for a fresh attempt on a later poll; the current attempt is retired"}
          ]

          held_issue = if ctx, do: held(ctx)["issue"], else: nil

          if held_issue == issue do
            base ++
              [
                {"factory release", "clear the held queue so automatic pickup can resume"}
              ]
          else
            base
          end
      end

    IO.puts("  Options:")

    for {command, what} <- options do
      IO.puts("    #{command} - #{what}")
    end
  end

  defp extra_checks(ctx) do
    opts = model_opts(ctx)

    models =
      if FactoryModels.configured?(opts[:path]) do
        case try_load(opts[:path]) do
          nil ->
            [{"models.json is valid", fn -> false end}]

          %{models: models, reviewer: reviewer} = config ->
            spare = FactoryModels.fallback_model(config)
            available = FactoryModels.installed(opts[:get]) || %{}

            grok_checks(ctx, config, opts) ++
              for(
                {label, %{"model" => m}} <- Enum.sort(models),
                do: {"#{label} (#{m}) available", fn -> Map.has_key?(available, m) end}
              ) ++
              if(reviewer,
                do: [
                  {"Local reviewer #{reviewer} qualified",
                   fn -> match?({:local, _}, FactoryModels.reviewer(opts)) end}
                ],
                else: []
              ) ++
              if(spare && is_nil(reviewer),
                do: [
                  {"Fallback reviewer #{spare} qualified",
                   fn -> match?({:local, _}, FactoryModels.qualified(spare, opts)) end}
                ],
                else: []
              )
        end
      else
        []
      end

    models ++ delivery_checks(ctx)
  end

  defp grok_checks(_ctx, %{grok: nil}, _opts), do: []

  defp grok_checks(ctx, config, opts) do
    problem = FactoryModels.grok_login(opts)
    model = config.grok["model"]

    [
      {"Default harness: #{FactoryModels.harness_text(config, config.default)}", fn -> true end},
      {problem || "Grok login", fn -> is_nil(problem) end},
      usage_check(ctx, "grok")
    ] ++
      if(config.review_harness == "grok",
        do: [
          {"Grok reviewer #{model} qualified",
           fn -> match?({:grok, _}, FactoryModels.grok_qualified(model, opts)) end}
        ],
        else: []
      )
  end

  defp try_load(path) do
    FactoryModels.load!(path)
  rescue
    _ -> nil
  end

  defp delivery_checks(ctx) do
    if ctx.config["auto_deliver"] == true,
      do: [
        {"gitleaks installed", fn -> !!System.find_executable("gitleaks") end},
        {"Fewer than 3 open factory PRs", fn -> FactoryQueue.open_prs!() < 3 end}
      ],
      else: []
  end

  defp extra_show(dir) do
    ledger = FactoryOps.read(Path.join(dir, "independent-review.json")) || %{}
    last = List.last(ledger["rounds"] || []) || %{}

    for f <- get_in(last, ["report", "findings"]) || [] do
      line("Finding", "#{f["severity"]} #{f["location"]}: #{f["problem"]} Fix: #{f["fix"]}")
    end

    if d = FactoryDeliver.read(dir) do
      line("Delivery", delivery_label(d))
      if d["pr"], do: line("PR", d["pr"])
      if d["followup_url"], do: line("Follow-up", d["followup_url"])

      if d["step"] == "parked" do
        {_problem, remedy, next} = parked_decision(d, dir, d["issue"])
        line("Reason", d["reason"])
        line("Problem", one_line(d["reason"], "Delivery parked."))
        line("Remedy", remedy)
        line("Next", next)
      end
    end

    :ok
  end

  defp model_note(%{"local" => %{"model" => model, "effort" => effort}, "fallback" => move}),
    do: " on #{model} (effort #{effort}, fallback). #{move["reason"]}"

  defp model_note(%{"local" => %{"model" => model}, "fallback" => move}),
    do: " on #{model} (fallback). #{move["reason"]}"

  defp model_note(%{"local" => %{"model" => model, "effort" => effort}}),
    do: " on #{model} (effort #{effort})"

  defp model_note(%{"local" => %{"model" => model}}), do: " on #{model}"

  defp model_note(%{"cloud" => %{"harness" => "grok", "model" => model, "effort" => effort}}),
    do: " on Grok (#{model}, effort #{effort})"

  defp model_note(%{"cloud" => %{"harness" => "grok", "model" => model}}),
    do: " on Grok (#{model})"

  defp model_note(%{"cloud" => %{"harness" => "codex", "model" => model, "effort" => effort}}),
    do: " on hosted Codex (#{model}, effort #{effort})"

  defp model_note(%{"cloud" => %{"harness" => "codex", "model" => model}}),
    do: " on hosted Codex (#{model})"

  defp model_note(%{"cloud" => %{"harness" => "codex", "effort" => effort}}),
    do: " on hosted Codex (effort #{effort})"

  defp model_note(%{"cloud" => %{"harness" => "grok", "effort" => effort}}),
    do: " on Grok (effort #{effort})"

  defp model_note(%{"priority" => priority}),
    do: " on hosted Codex (effort #{FactoryModels.effort_for_priority(priority)})"

  defp model_note(_row), do: " on hosted Codex"

  defp effort_note(%{codex: %{"effort" => effort}}, "codex") when is_binary(effort),
    do: " (effort #{effort})"

  defp effort_note(%{grok: %{"effort" => effort}}, "grok") when is_binary(effort),
    do: " (effort #{effort})"

  defp effort_note(_config, _harness), do: " (effort by priority)"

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
  defp section(name, text), do: IO.puts("#{section_header(name)}\n#{text}\n")

  defp label(%{"run" => dir, "status" => status}) do
    cond do
      File.exists?(Path.join(dir, "cleanup.done")) -> "merged"
      d = FactoryDeliver.read(dir) -> delivery_label(d)
      status == "ready_for_review" and File.exists?(Path.join(dir, "commit.json")) -> "committed"
      status == "ready_for_review" -> "ready to publish"
      status == "blocked" -> "parked (worker needs input)"
      status == "needs_attention" -> "failed"
      true -> "in progress or interrupted"
    end
  end

  defp reconcile_lines(ctx) do
    entries =
      try do
        FactoryQueue.sweep(ctx.queue)
      rescue
        _ -> []
      end

    for entry <- entries,
        entry["classification"] in [
          "adopt",
          "republish",
          "requeue",
          "needs_decision",
          "parked",
          "retireable"
        ] do
      IO.puts(
        "  Unreconciled #{entry["issue"]} (#{entry["classification"]}): #{entry["reason"]} Next: factory adopt #{entry["issue"]}"
      )
    end

    :ok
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

  defp route(ctx, found) do
    rows =
      if FactoryQueue.auto_deliver?(),
        do: FactoryQueue.limit([found], ctx.queue, &FactoryQueue.open_prs!/0),
        else: [found]

    rows = FactoryQueue.route(ctx.queue, rows, model_opts(ctx))

    case FactoryQueue.preview(ctx.queue, rows) do
      %{skipped: [%{reasons: reasons}]} -> {:error, reasons}
      %{busy: true} -> {:error, ["The queue is busy or held."]}
      %{candidate: row} -> {:ok, row}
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

    if ctx.config["auto_deliver"] == true,
      do: System.put_env("FACTORY_AUTO_DELIVER", "1"),
      else: System.delete_env("FACTORY_AUTO_DELIVER")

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

  defp line(name, value) do
    enabled = Process.get(:factory_cli_color, false)
    IO.puts("#{paint(String.pad_trailing(name, 10), "36", enabled)} #{value}")
  end

  def changed_files(diff) do
    count = diff |> String.split("\n") |> Enum.count(&String.starts_with?(&1, "diff --git "))
    if count == 1, do: "1 file changed", else: "#{count} files changed"
  end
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
