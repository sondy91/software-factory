defmodule FactoryOps do
  @moduledoc "Failure diagnosis, notifications, sleep prevention and staged dependencies."

  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/
  @months ~w(jan feb mar apr may jun jul aug sep oct nov dec)
  @secret ~r/(?:lin_api_|gh[pousr]_|github_pat_|\bsk-)[A-Za-z0-9_-]+|bearer\s+\S+/i

  def state_root,
    do: Path.join(System.user_home!(), "Library/Application Support/SoftwareFactory")

  # --- Private records ---

  def read(path) do
    with {:ok, %{type: :regular, size: size}} when size <= 4_000_000 <- File.lstat(path),
         {:ok, body} <- File.read(path),
         {:ok, value} <- JSON.decode(body) do
      value
    else
      _ -> nil
    end
  end

  def write!(path, value) do
    temporary = path <> "." <> Base.encode16(:crypto.strong_rand_bytes(6))

    try do
      File.open!(temporary, [:write, :exclusive, :binary], fn file ->
        File.chmod!(temporary, 0o600)
        :ok = IO.binwrite(file, JSON.encode!(value))
        :ok = :file.sync(file)
      end)

      File.rename!(temporary, path)
    after
      File.rm(temporary)
    end

    value
  end

  def clean(text, limit \\ 1000) do
    text
    |> to_string()
    |> String.replace_invalid("?")
    |> String.replace(~r/\e\[[0-9;?]*[A-Za-z]/, "")
    |> String.replace(@secret, "[redacted]")
    |> String.replace(~r/[\x00-\x08\x0b-\x1f\x7f]/, " ")
    |> String.slice(0, limit)
  end

  # An issue title on one safe line, or nil.
  def title(text, limit \\ 120)

  def title(text, limit) when is_binary(text) do
    case text |> clean(1000) |> String.split() |> Enum.join(" ") do
      "" ->
        nil

      line ->
        if String.length(line) > limit,
          do: String.trim_trailing(String.slice(line, 0, limit - 3)) <> "...",
          else: line
    end
  end

  def title(_, _), do: nil

  def named(issue, text) do
    case title(text) do
      nil -> issue
      title -> "#{issue} (#{title})"
    end
  end

  # --- Failure diagnosis ---

  def session_file(codex_home, session_id) when is_binary(codex_home) and is_binary(session_id) do
    case Regex.run(@uuid, session_id) do
      [thread] ->
        Path.join([codex_home, "sessions", "*", "*", "*", "rollout-*-#{thread}.jsonl"])
        |> Path.wildcard()
        |> List.first()

      _ ->
        nil
    end
  end

  def session_file(_, _), do: nil

  def session_events(nil), do: []

  def session_events(path) do
    path
    |> File.stream!()
    |> Stream.map(&JSON.decode/1)
    |> Stream.flat_map(fn
      {:ok, %{"payload" => %{} = payload} = event} -> [{event["type"], payload}]
      _ -> []
    end)
    |> Enum.to_list()
  rescue
    _ -> []
  end

  def codex_error(path) do
    events = session_events(path)

    error =
      events
      |> Enum.reverse()
      |> Enum.find_value(fn
        {"event_msg", %{"type" => "task_complete", "error" => %{} = error} = done} ->
          {error, done["completed_at"]}

        {"event_msg", %{"type" => "error"} = error} ->
          {error, nil}

        _ ->
          nil
      end)

    case error do
      nil ->
        nil

      {error, completed} ->
        code =
          case error["codex_error_info"] do
            code when is_binary(code) -> code
            %{} = map when map_size(map) == 1 -> hd(Map.keys(map))
            _ -> "codex_error"
          end

        message = clean(error["message"] || "Codex reported an error")
        now = if is_integer(completed), do: completed, else: System.os_time(:second)

        resets =
          for {"event_msg", %{"type" => "token_count", "rate_limits" => %{} = limits}} <- events,
              window <- [limits["primary"], limits["secondary"]],
              is_map(window) and is_integer(window["resets_at"]) and
                is_number(window["used_percent"]) and window["used_percent"] >= 100,
              do: window["resets_at"]

        %{
          "code" => code,
          "message" => message,
          "resets_at" =>
            if(code == "usage_limit_exceeded",
              do: Enum.max(resets, fn -> parse_reset(message, now) end)
            )
        }
    end
  end

  def session_model(path) do
    path
    |> session_events()
    |> Enum.find_value(fn
      {"turn_context", %{"model" => model}} when is_binary(model) -> model
      {_, %{"thread_settings" => %{"model" => model}}} when is_binary(model) -> model
      _ -> nil
    end)
  end

  # Codex phrases resets as "try again at 3:31 PM." or "try again at Dec 26th, 2026 3:58 PM."
  def parse_reset(message, now) do
    fallback = now + 3600

    pattern =
      ~r/try again at (?:([A-Za-z]{3})[a-z]* (\d{1,2})(?:st|nd|rd|th)?,? (\d{4}),? )?(\d{1,2}):(\d{2})\s*([AP]M)/i

    case Regex.run(pattern, message) do
      [_, month, day, year, hour, minute, half] ->
        hour = rem(String.to_integer(hour), 12) + if(String.upcase(half) == "PM", do: 12, else: 0)
        time = {hour, String.to_integer(minute), 0}
        {today, _} = :calendar.system_time_to_local_time(now, :second)

        date =
          if month == "" do
            today
          else
            index = Enum.find_index(@months, &(&1 == String.downcase(month))) || -1
            {String.to_integer(year), index + 1, String.to_integer(day)}
          end

        with true <- :calendar.valid_date(date),
             [utc | _] <- :calendar.local_time_to_universal_time_dst({date, time}) do
          at = :calendar.datetime_to_gregorian_seconds(utc) - 62_167_219_200
          at = if month == "" and at < now - 60, do: at + 86_400, else: at
          # Codex rounds to the minute.
          at + 60
        else
          _ -> fallback
        end

      _ ->
        fallback
    end
  end

  def untouched?(state) when is_map(state) do
    workspace = state["workspace"]
    git = &System.cmd("git", ["-C", workspace | &1], stderr_to_stdout: true)

    is_binary(workspace) and File.dir?(workspace) and
      git.(["rev-parse", "HEAD"]) == {"#{state["base_sha"]}\n", 0} and
      git.(["status", "--porcelain", "--ignored", "--untracked-files=all"]) == {"", 0}
  end

  def untouched?(_), do: false

  # --- Grok adapter records (ADR 0009) ---

  def grok_result(run) do
    case read(Path.join(run, "grok-result.json")) do
      %{} = result -> result
      _ -> %{}
    end
  end

  # True when the adapter confirmed that this exact session and its processes ended.
  def grok_ended?(run, session_id) do
    is_binary(session_id) and session_id != "unavailable" and
      match?(
        %{"session_id" => ^session_id, "processes_ended" => true, "status" => status}
        when status in ["finished", "failed"],
        grok_result(run)
      )
  end

  def grok_error(run, outcome) do
    case grok_result(run) do
      %{"status" => "failed", "code" => code, "session_id" => session} = result
      when is_binary(code) ->
        same? = outcome["session_id"] in [nil, "unavailable", session]
        # Only a confirmed stop of this same session may count as a usage limit.
        limit? =
          code == "usage_limit_exceeded" and grok_ended?(run, outcome["session_id"]) and
            is_integer(result["resets_at"])

        if same? do
          %{
            "code" =>
              if(code == "usage_limit_exceeded" and not limit?, do: "grok_error", else: code),
            "message" => clean(result["message"] || "Grok reported an error"),
            "resets_at" => if(limit?, do: result["resets_at"])
          }
        end

      %{"status" => "running"} ->
        %{
          "code" => "grok_processes",
          "message" => "The Grok adapter stopped without confirming cleanup.",
          "resets_at" => nil
        }

      _ ->
        nil
    end
  end

  # Refuse to keep or pass on anything from a Grok run that may hold its login.
  def grok_gate!(run, state) do
    if state["harness"] == "grok" do
      outcome = read(Path.join([run, "work", ".factory-outcome.json"])) || %{}
      result = grok_result(run)

      unless grok_ended?(run, outcome["session_id"]),
        do: raise("The Grok adapter did not confirm that its processes ended.")

      if result["code"] == "grok_leak",
        do: raise("The Grok run exposed a Grok credential. Inspect it locally.")

      files =
        for name <- ~w(report proposals access),
            do: Path.join(state["workspace"], ".factory-worker-#{name}.json")

      grok_screen!(files ++ [Path.join(run, "report.json")])
    end

    :ok
  end

  def grok_finished!(run, state, outcome) do
    if state["harness"] == "grok" do
      unless grok_ended?(run, outcome["session_id"]) and
               match?(%{"status" => "finished"}, grok_result(run)),
             do: raise("The Grok adapter did not confirm a finished run.")
    end

    :ok
  end

  def grok_screen!(files, env \\ []) do
    case System.cmd("node", [Path.join(__DIR__, "grok-session.mjs"), "screen" | files],
           env: [{"LINEAR_API_KEY", nil} | env],
           stderr_to_stdout: true
         ) do
      {out, 0} ->
        case JSON.decode(out) do
          {:ok, %{"leak" => false}} -> :ok
          {:ok, %{"leak" => true}} -> raise("Grok output contains a Grok credential.")
          _ -> raise("Could not screen Grok output for credentials.")
        end

      _ ->
        raise("Could not screen Grok output for credentials.")
    end
  end

  def grok_screen_text!(run, %{"harness" => "grok"}, text) do
    path = Path.join(run, "grok-screen.tmp")
    File.write!(path, text)
    File.chmod!(path, 0o600)

    try do
      grok_screen!([path])
    after
      File.rm(path)
    end
  end

  def grok_screen_text!(_run, _state, _text), do: :ok

  # Readable lines from the saved Grok events.
  def grok_lines(run) do
    path = Path.join(run, "grok-events.jsonl")

    lines =
      if match?({:ok, %{type: :regular}}, File.lstat(path)) do
        path
        |> File.stream!()
        |> Stream.flat_map(fn line ->
          case JSON.decode(line) do
            {:ok, %{"type" => "assistant", "message" => %{"content" => blocks}}}
            when is_list(blocks) ->
              Enum.flat_map(blocks, &grok_line/1)

            {:ok, %{"type" => "redacted", "note" => note}} ->
              ["ERROR: " <> clean(note, 200)]

            _ ->
              []
          end
        end)
        |> Enum.to_list()
      else
        []
      end

    case grok_result(run) do
      %{"status" => "failed", "message" => message} -> lines ++ ["ERROR: " <> clean(message, 600)]
      _ -> lines
    end
  rescue
    _ -> []
  end

  defp grok_line(%{"type" => "text", "text" => text}) when is_binary(text),
    do: [clean(text, 600)]

  defp grok_line(%{"type" => "tool_use", "input" => %{"command" => command}})
       when is_binary(command),
       do: ["$ " <> clean(command, 200)]

  defp grok_line(%{"type" => "tool_use", "name" => name, "input" => %{} = input})
       when is_binary(name) do
    target =
      Enum.find_value(~w(target_file file_path path target_directory pattern), "", fn key ->
        if is_binary(input[key]), do: input[key]
      end)

    [String.trim(clean("#{name} #{target}", 200))]
  end

  defp grok_line(_), do: []

  def diagnose(run, reason, codex_home \\ System.get_env("CODEX_HOME")) do
    state = read(Path.join(run, "run.json")) || %{}
    outcome = read(Path.join([run, "work", ".factory-outcome.json"])) || %{}

    error =
      if state["harness"] == "grok",
        do: grok_error(run, outcome),
        else: codex_error(session_file(state["codex_home"] || codex_home, outcome["session_id"]))

    %{
      "time" => DateTime.to_iso8601(DateTime.utc_now()),
      "reason" => clean(reason),
      "code" => (error && error["code"]) || "run_failed",
      "message" => (error && error["message"]) || clean(reason),
      "resets_at" => error && error["resets_at"],
      "worker_outcome" => outcome["outcome"],
      "session_id" => outcome["session_id"],
      # Grok handoffs never depend on this, and its Git metadata is untrusted.
      "untouched" => not is_nil(error) and state["harness"] != "grok" and untouched?(state),
      "log_tail" => tail(Path.join(run, "controller-output.log"), 15)
    }
  end

  def tail(path, lines) do
    case File.lstat(path) do
      {:ok, %{type: :regular, size: size}} ->
        {:ok, file} = :file.open(path, [:read, :binary, :raw])
        offset = max(size - 512_000, 0)
        data = :file.pread(file, offset, size - offset)
        :file.close(file)

        case data do
          {:ok, body} ->
            body
            |> String.replace_invalid("?")
            |> String.replace(~r/\e\[[0-9;?]*[A-Za-z]/, "")
            |> String.split("\n", trim: true)
            # Drop the redrawn Symphony dashboard.
            |> Enum.reject(&(String.trim(&1) == "" or String.starts_with?(&1, ~w(│ ╭ ╰ ├))))
            |> Enum.take(-lines)
            |> Enum.join("\n")
            |> clean(16_000)

          _ ->
            ""
        end

      _ ->
        ""
    end
  end

  # --- Commit messages ---

  def commit_message(diff, issue, title) do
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

  # --- Host integration ---

  def notify(title, body) do
    if System.get_env("FACTORY_NOTIFY") != "0" and File.exists?("/usr/bin/osascript") do
      System.cmd(
        "/usr/bin/osascript",
        [
          "-e",
          "on run argv",
          "-e",
          "display notification (item 2 of argv) with title \"Software Factory\" subtitle (item 1 of argv)",
          "-e",
          "end run",
          clean(title, 80),
          clean(body, 200)
        ],
        stderr_to_stdout: true,
        env: [{"LINEAR_API_KEY", nil}]
      )
    end

    :ok
  rescue
    _ -> :ok
  end

  def awake(fun) do
    port =
      if File.exists?("/usr/bin/caffeinate"),
        do:
          Port.open({:spawn_executable, "/usr/bin/caffeinate"}, [
            :exit_status,
            args: ["-i", "-s", "-w", System.pid()]
          ])

    try do
      fun.()
    after
      with true <- is_port(port), {:os_pid, pid} <- Port.info(port, :os_pid) do
        System.cmd("/bin/kill", [Integer.to_string(pid)], stderr_to_stdout: true)
      end
    end
  end

  # --- Cached dependencies ---

  # Returns a cached node_modules directory built from the trusted base lockfile, or nil.
  def deps_cache(source, cache \\ Path.join(state_root(), "cache/deps"), install \\ &npm_ci/1) do
    lock = Path.join(source, "package-lock.json")
    manifest = Path.join(source, "package.json")

    if File.regular?(lock) and File.regular?(manifest) do
      key =
        :crypto.hash(:sha256, [File.read!(manifest), File.read!(lock)])
        |> Base.encode16(case: :lower)
        |> binary_part(0, 24)

      entry = Path.join(cache, key)
      modules = Path.join(entry, "node_modules")

      cond do
        File.dir?(modules) ->
          modules

        true ->
          File.mkdir_p!(cache)
          File.chmod!(cache, 0o700)
          staging = entry <> "." <> Base.encode16(:crypto.strong_rand_bytes(4))
          File.mkdir!(staging)

          try do
            File.cp!(lock, Path.join(staging, "package-lock.json"))
            File.cp!(manifest, Path.join(staging, "package.json"))

            if install.(staging) == 0 and File.dir?(Path.join(staging, "node_modules")) do
              _ = File.rename(staging, entry)
              if File.dir?(modules), do: modules
            end
          after
            File.rm_rf(staging)
          end
      end
    end
  rescue
    _ -> nil
  end

  defp npm_ci(dir) do
    {_, status} =
      System.cmd("npm", ["ci", "--ignore-scripts", "--no-audit", "--no-fund"],
        cd: dir,
        stderr_to_stdout: true,
        env: [{"LINEAR_API_KEY", nil}]
      )

    status
  end

  def stage_deps(nil, _workspace), do: false

  def stage_deps(modules, workspace) do
    target = Path.join(workspace, "node_modules")

    File.lstat(target) == {:error, :enoent} and
      match?(
        {_, 0},
        System.cmd("git", ["-C", workspace, "check-ignore", "-q", "node_modules/x"],
          stderr_to_stdout: true
        )
      ) and
      match?(
        {_, 0},
        System.cmd("cp", copy_flags() ++ [modules, target], stderr_to_stdout: true)
      )
  end

  defp copy_flags, do: if(:os.type() == {:unix, :darwin}, do: ["-cR"], else: ["-R"])

  def unstage_deps(workspace) do
    target = Path.join(workspace, "node_modules")

    case File.lstat(target) do
      {:ok, %{type: :directory}} ->
        System.cmd("chmod", ["-R", "u+rwX", target], stderr_to_stdout: true)
        File.rm_rf!(target)

      {:ok, _} ->
        File.rm!(target)

      _ ->
        :ok
    end

    :ok
  end

  def with_deps(modules, workspace, fun) do
    staged = stage_deps(modules, workspace)

    try do
      fun.()
    after
      if staged, do: unstage_deps(workspace)
    end
  end
end
