defmodule FactoryConsole.QuestRead do
  @moduledoc """
  Single read contract for one real quest and its worker assignments.

  Reads only `run-state.json` (ADR 0012) from explicitly configured local
  run roots, using the same safety bounds as `RunRoots`: absolute paths,
  no symlinks, a size bound, and a re-check that the file did not change
  while reading. The stored quest is re-projected through
  `FactoryConsole.Guild`, so the console shows the same trusted-evidence
  state the controller recorded — never a re-interpretation. Attempts
  surface the runtime assignments the controller observed at launch.

  Read-only: loading never writes, fetches, or mutates anything.
  """

  alias FactoryConsole.Guild

  @max_file_bytes 256 * 1024
  @max_root_entries 100

  @evidence_keys ~w(
    id kind repository_id pr_number workflow job conclusion criteria_revision
    criterion_id decision review_commit base_ref merge_sha
  )

  @doc """
  Loads every quest-bearing run under `roots`.

  Returns `{projections, errors}`. Runs without a quest are skipped
  silently; malformed or unsafe records are reported, not guessed at.
  """
  def load_roots(roots) when is_list(roots) do
    Enum.reduce(roots, {[], []}, fn root, {projections, errors} ->
      case load_root(root) do
        {:ok, loaded, root_errors} -> {projections ++ loaded, errors ++ root_errors}
        {:error, error} -> {projections, errors ++ [error]}
      end
    end)
  end

  @doc "Project one decoded `run-state.json` map. Returns `:error` when it has no usable quest."
  def from_state(%{"schema_version" => 1} = state) do
    with %{"outcome" => outcome, "observations" => observations} <- state["quest"],
         true <- is_map(outcome) and is_list(observations),
         {:ok, outcome_atom} <- to_outcome(state, outcome),
         {:ok, observations_atom} <- to_observations(observations) do
      {:ok,
       %{
         run_id: state["run_id"] || Path.basename(state["_dir"] || ""),
         issue: state["issue_key"],
         status: state["status"],
         quest: Guild.project(outcome_atom, observations_atom),
         worker_id: worker_id(state["attempts"] || []),
         assignments: assignments(state["attempts"] || [])
       }}
    else
      _ -> :error
    end
  end

  def from_state(_), do: :error

  defp load_root(root) when not is_binary(root) or root == "" do
    {:error, %{path: inspect(root), reason: "run root must be a non-empty absolute path"}}
  end

  defp load_root(root) do
    if Path.type(root) != :absolute do
      {:error, %{path: root, reason: "run root must be an absolute path"}}
    else
      with {:ok, stat} <- safe_stat(root, "run root"),
           true <- stat.type == :directory,
           {:ok, dirs, dir_errors} <- run_dirs(root) do
        {projections, errors} =
          Enum.reduce(dirs, {[], dir_errors}, fn dir, {projections, errors} ->
            case load_dir(dir) do
              {:ok, projection} -> {projections ++ [projection], errors}
              :skip -> {projections, errors}
              {:error, error} -> {projections, errors ++ [error]}
            end
          end)

        {:ok, projections, errors}
      else
        {:error, _} = error -> error
        false -> {:error, %{path: root, reason: "run root is not a directory"}}
      end
    end
  end

  defp run_dirs(root) do
    if regular_file?(Path.join(root, "run-state.json")) do
      {:ok, [root], []}
    else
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
                    if regular_file?(Path.join(dir, "run-state.json")) do
                      {dirs ++ [dir], errors}
                    else
                      {dirs, errors}
                    end

                  _ ->
                    {dirs, errors}
                end
              end)

            if dirs == [] and errors == [] do
              {:error, %{path: root, reason: "no run directories with run-state.json found"}}
            else
              {:ok, dirs, errors}
            end
          end
      end
    end
  end

  defp load_dir(dir) do
    case read_json(Path.join(dir, "run-state.json")) do
      {:error, _} = error ->
        error

      {:ok, state} ->
        case from_state(Map.put(state, "_dir", dir)) do
          {:ok, projection} -> {:ok, projection}
          :error -> :skip
        end
    end
  end

  defp worker_id(attempts) do
    Enum.find_value(attempts, fn attempt ->
      get_in(attempt, ["worker", "worker_id"])
    end)
  end

  defp assignments(attempts) do
    for attempt <- attempts, is_map(attempt) do
      assignment = get_in(attempt, ["worker", "assignment"]) || %{}

      %{
        attempt: attempt["attempt"],
        status: attempt["status"],
        started_at: attempt["started_at"],
        ended_at: attempt["ended_at"],
        harness: assignment["harness"],
        model: assignment["model"],
        provider: assignment["provider"],
        assignment_id: assignment["assignment_id"],
        source: assignment["source"]
      }
    end
  end

  defp to_outcome(state, outcome) do
    required =
      for check <- outcome["required_checks"] || [],
          is_map(check) and is_binary(check["workflow"]) and is_binary(check["job"]),
          do: %{workflow: check["workflow"], job: check["job"]}

    if is_binary(outcome["id"]) and is_binary(outcome["candidate_sha"]) and
         is_binary(outcome["criteria_revision"]) and is_binary(outcome["policy_version"]) and
         is_list(outcome["required_criteria"]) do
      {:ok,
       %{
         id: outcome["id"],
         issue: state["issue_key"],
         worker_id: worker_id(state["attempts"] || []),
         criteria_revision: outcome["criteria_revision"],
         policy_version: outcome["policy_version"],
         required_criteria: outcome["required_criteria"],
         required_checks: required,
         repository_id: outcome["repository_id"],
         pr_number: outcome["pr_number"],
         base_ref: outcome["base_ref"],
         candidate_sha: outcome["candidate_sha"]
       }}
    else
      :error
    end
  end

  defp to_observations(observations) do
    Enum.reduce_while(observations, {:ok, []}, fn observation, {:ok, acc} ->
      case to_observation(observation) do
        {:ok, converted} -> {:cont, {:ok, acc ++ [converted]}}
        :error -> {:halt, :error}
      end
    end)
  end

  defp to_observation(observation) when is_map(observation) do
    with {:ok, occurred_at} <- parse_time(observation["occurred_at"]),
         {:ok, recorded_at} <- parse_time(observation["recorded_at"]),
         true <-
           is_integer(observation["schema_version"]) and is_binary(observation["kind"]) and
             is_binary(observation["source"]) and is_binary(observation["occurrence_key"]) and
             is_binary(observation["outcome_id"]) and is_binary(observation["candidate_sha"]) and
             is_binary(observation["policy_version"]) and is_list(observation["evidence"]) do
      {:ok,
       %{
         schema_version: observation["schema_version"],
         outcome_id: observation["outcome_id"],
         run_id: observation["run_id"],
         attempt_id: observation["attempt_id"],
         candidate_sha: observation["candidate_sha"],
         policy_version: observation["policy_version"],
         event_id: observation["event_id"],
         kind: observation["kind"],
         source: observation["source"],
         occurrence_key: observation["occurrence_key"],
         occurred_at: occurred_at,
         recorded_at: recorded_at,
         verifier: %{
           kind: get_in(observation, ["verifier", "kind"]),
           id: get_in(observation, ["verifier", "id"])
         },
         evidence: Enum.map(observation["evidence"], &atomize_evidence/1)
       }}
    else
      _ -> :error
    end
  end

  defp to_observation(_), do: :error

  defp atomize_evidence(evidence) when is_map(evidence) do
    Map.new(evidence, fn
      # Allowlisted keys only, so atom creation is bounded to this set.
      {key, value} when key in @evidence_keys -> {String.to_atom(key), value}
      {key, value} -> {key, value}
    end)
  end

  defp atomize_evidence(other), do: other

  defp parse_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      _ -> :error
    end
  end

  defp parse_time(_), do: :error

  defp regular_file?(path) do
    case File.lstat(path) do
      {:ok, %{type: :regular}} -> true
      _ -> false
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
end
