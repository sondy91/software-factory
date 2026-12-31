defmodule FactoryConsole.RunRoots do
  @moduledoc """
  Read-only adapter for explicitly selected local factory run records.

  A run root is either one run directory containing `run.json` and
  `report.json`, or a parent directory (such as `queue/runs`) whose immediate
  subdirectories are run directories. Only the files named here are read,
  each with a size bound and a re-check that it did not change while reading.
  Symlinked roots, directories, or files are rejected.

  Records carry no structured test, CI, or pull-request result, so local
  observations always keep `tests: :missing`, `ci: :missing`, and `pr: nil`.
  A `ready` report therefore classifies as `:uncertain`, never
  `:review_ready`. Free-text test output is never rendered.
  """

  alias FactoryConsole.Run

  @max_file_bytes 256 * 1024
  @max_root_entries 100

  @doc "Configured roots from application config, else `FACTORY_CONSOLE_RUN_ROOTS`."
  def configured_roots do
    case Application.get_env(:factory_console, :run_roots, []) do
      roots when is_list(roots) and roots != [] ->
        Enum.filter(roots, &(is_binary(&1) and &1 != ""))

      _ ->
        case System.get_env("FACTORY_CONSOLE_RUN_ROOTS") do
          nil ->
            []

          value ->
            value
            |> String.split(",")
            |> Enum.map(&String.trim/1)
            |> Enum.reject(&(&1 == ""))
        end
    end
  end

  @doc """
  Loads every readable run under `roots`.

  Returns `{runs, errors}`. A run that fails any safety or shape check is
  omitted and reported as `%{path: ..., reason: ...}` instead of being
  guessed at. Loading never writes.
  """
  def load(roots) when is_list(roots) do
    Enum.reduce(roots, {[], []}, fn root, {runs, errors} ->
      case load_root(root) do
        {:ok, loaded, root_errors} -> {runs ++ loaded, errors ++ root_errors}
        {:error, error} -> {runs, errors ++ [error]}
      end
    end)
  end

  defp load_root(root) when not is_binary(root) or root == "" do
    {:error, %{path: inspect(root), reason: "run root must be a non-empty absolute path"}}
  end

  defp load_root(root) do
    if Path.type(root) != :absolute do
      {:error, %{path: root, reason: "run root must be an absolute path"}}
    else
      with {:ok, stat} <- safe_stat(root, "run root"),
           true <- stat.type == :directory,
           {:ok, dir, dir_errors} <- run_dirs(root) do
        {runs, errors} =
          Enum.reduce(dir, {[], dir_errors}, fn run_dir, {runs, errors} ->
            case load_run(run_dir) do
              {:ok, run} -> {runs ++ [run], errors}
              {:error, error} -> {runs, errors ++ [error]}
            end
          end)

        {:ok, runs, errors}
      else
        {:error, _} = error -> error
        false -> {:error, %{path: root, reason: "run root is not a directory"}}
      end
    end
  end

  defp run_dirs(root) do
    case File.lstat(Path.join(root, "run.json")) do
      {:ok, %{type: :symlink}} ->
        {:error, %{path: Path.join(root, "run.json"), reason: "symlinked run.json rejected"}}

      {:ok, %{type: :regular}} ->
        {:ok, [root], []}

      _ ->
        case safe_list(root) do
          {:error, _} = error ->
            error

          {:ok, entries} ->
            if length(entries) > @max_root_entries do
              {:error, %{path: root, reason: "run root has too many entries"}}
            else
              {dirs, errors} =
                entries
                |> Enum.sort()
                |> Enum.map(&Path.join(root, &1))
                |> Enum.reduce({[], []}, fn dir, {dirs, errors} ->
                  case File.lstat(dir) do
                    {:ok, %{type: :symlink}} ->
                      {dirs, errors ++ [%{path: dir, reason: "symlinked run directory rejected"}]}

                    {:ok, %{type: :directory}} ->
                      if regular_file?(Path.join(dir, "run.json")) do
                        {dirs ++ [dir], errors}
                      else
                        {dirs, errors}
                      end

                    _ ->
                      {dirs, errors}
                  end
                end)

              if dirs == [] and errors == [] do
                {:error, %{path: root, reason: "no run directories with run.json found"}}
              else
                {:ok, dirs, errors}
              end
            end
        end
    end
  end

  defp regular_file?(path) do
    case File.lstat(path) do
      {:ok, %{type: :regular}} -> true
      _ -> false
    end
  end

  defp load_run(dir) do
    with {:ok, run_record} <- read_json(Path.join(dir, "run.json")),
         {:ok, report} <- read_json(Path.join(dir, "report.json")),
         :ok <- validate(run_record, report),
         {:ok, observed_at} <- observed_at(Path.join(dir, "report.json")),
         {:ok, commit} <- optional_commit(dir),
         {:ok, attempt} <- optional_attempt(dir),
         :ok <- validate_operator_review(dir, run_record) do
      {:ok, to_run(dir, run_record, report, observed_at, commit, attempt)}
    end
  end

  defp to_run(dir, run_record, report, observed_at, commit, attempt) do
    proposal = clean_text(report["improvement"])

    %Run{
      id: Path.basename(dir),
      issue: run_record["issue_key"],
      attempt: attempt,
      observed_at: observed_at,
      source: :local_file,
      stage: stage_for(report["status"]),
      problem: if(report["status"] == "blocked", do: clean_text(report["summary"])),
      remedy: if(report["status"] == "blocked", do: proposal),
      summary: clean_text(report["summary"]),
      proposal: proposal,
      commit: commit,
      issue_url: valid_url(run_record["issue_url"])
    }
  end

  defp stage_for("blocked"), do: :blocked
  defp stage_for("failed"), do: :failed
  defp stage_for("error"), do: :failed
  defp stage_for(_other), do: :uncertain

  defp validate(run_record, report) do
    cond do
      not (is_binary(run_record["issue_key"]) and
               Regex.match?(~r/^AS-\d+$/, run_record["issue_key"])) ->
        {:error, %{path: "run.json", reason: "missing or invalid issue_key"}}

      not is_binary(run_record["issue_id"]) or run_record["issue_id"] == "" ->
        {:error, %{path: "run.json", reason: "missing issue_id"}}

      report["issue"] != run_record["issue_key"] ->
        {:error,
         %{
           path: "report.json",
           reason: "report issue does not match run.json issue_key"
         }}

      not is_binary(report["status"]) or report["status"] == "" ->
        {:error, %{path: "report.json", reason: "missing report status"}}

      not is_binary(report["summary"]) or report["summary"] == "" ->
        {:error, %{path: "report.json", reason: "missing report summary"}}

      true ->
        :ok
    end
  end

  # Durable controller state (ADR 0012) is optional for legacy runs; when
  # present it is the authority for the attempt number, and a malformed
  # file is reported rather than guessed at.
  defp optional_attempt(dir) do
    path = Path.join(dir, "run-state.json")

    if File.regular?(path) do
      case read_json(path) do
        {:ok, %{"schema_version" => 1, "attempts" => attempts}} when is_list(attempts) ->
          {:ok, List.last(attempts, %{}) |> Map.get("attempt")}

        {:ok, _} ->
          {:error, %{path: path, reason: "run-state.json is not schema v1"}}

        {:error, _} = error ->
          error
      end
    else
      {:ok, nil}
    end
  end

  defp optional_commit(dir) do
    path = Path.join(dir, "commit.json")

    if File.regular?(path) do
      case read_json(path) do
        {:ok, %{"commit" => commit}} when is_binary(commit) and commit != "" ->
          {:ok, commit}

        {:ok, _} ->
          {:error, %{path: path, reason: "commit.json has no commit"}}

        {:error, _} = error ->
          error
      end
    else
      {:ok, nil}
    end
  end

  defp validate_operator_review(dir, run_record) do
    path = Path.join(dir, "operator-review.json")

    if File.regular?(path) do
      case read_json(path) do
        {:ok, %{"issue" => issue}} ->
          if issue == run_record["issue_key"] do
            :ok
          else
            {:error, %{path: path, reason: "operator-review issue does not match run"}}
          end

        {:ok, _} ->
          {:error, %{path: path, reason: "operator-review issue does not match run"}}

        {:error, _} = error ->
          error
      end
    else
      :ok
    end
  end

  defp observed_at(path) do
    case File.stat(path) do
      {:ok, %{mtime: mtime}} ->
        {:ok,
         mtime
         |> to_naive_datetime()
         |> DateTime.from_naive!("Etc/UTC")}

      _ ->
        {:error, %{path: path, reason: "cannot read report.json modification time"}}
    end
  end

  defp to_naive_datetime(%NaiveDateTime{} = mtime), do: mtime
  defp to_naive_datetime({{_, _, _}, {_, _, _}} = mtime), do: NaiveDateTime.from_erl!(mtime)

  defp read_json(path) do
    case safe_stat(path, "record") do
      {:error, _} = error ->
        error

      {:ok, stat} ->
        cond do
          stat.type != :regular or stat.size > @max_file_bytes ->
            {:error, %{path: path, reason: "record is not a regular file within the size bound"}}

          true ->
            with {:ok, content} <- File.read(path),
                 {:ok, after_stat} <- File.lstat(path),
                 true <-
                   after_stat.type == :regular and after_stat.size == stat.size and
                     after_stat.mtime == stat.mtime and after_stat.inode == stat.inode,
                 {:ok, decoded} <- Jason.decode(content),
                 true <- is_map(decoded) do
              {:ok, decoded}
            else
              {:error, _} -> {:error, %{path: path, reason: "record is unreadable or malformed"}}
              false -> {:error, %{path: path, reason: "record changed while being read"}}
            end
        end
    end
  end

  defp safe_stat(path, label) do
    case File.lstat(path) do
      {:ok, %{type: :symlink}} ->
        {:error, %{path: path, reason: "symlinked #{label} rejected"}}

      {:ok, _stat} = ok ->
        ok

      {:error, _reason} ->
        {:error, %{path: path, reason: "missing #{label}"}}
    end
  end

  defp safe_list(path) do
    case File.lstat(path) do
      {:ok, %{type: :symlink}} ->
        {:error, %{path: path, reason: "symlinked run root rejected"}}

      {:ok, _} ->
        case File.ls(path) do
          {:ok, entries} -> {:ok, entries}
          {:error, _} -> {:error, %{path: path, reason: "run root is unreadable"}}
        end

      {:error, _} ->
        {:error, %{path: path, reason: "missing run root"}}
    end
  end

  defp clean_text(nil), do: nil

  defp clean_text(value) when is_binary(value) do
    if String.trim(value) |> String.downcase() == "none", do: nil, else: value
  end

  defp clean_text(_), do: nil

  defp valid_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host, userinfo: nil} when is_binary(host) ->
        if host == "linear.app" or String.ends_with?(host, ".linear.app"), do: url, else: nil

      _ ->
        nil
    end
  end

  defp valid_url(_), do: nil
end
