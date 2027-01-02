defmodule FactoryWorkerIdentity do
  @moduledoc """
  Logical worker identity (AS-110, ADR 0013).

  One profile is one logical worker. Its `worker_id` is stable across
  model, provider, host, and session changes, and across controller
  restarts: the profile is reloaded from its durable, controller-owned
  file instead of being regenerated per attempt.

  Runtime detail lives in separate runtime assignments, never on the
  profile itself. Each assignment records the harness, provider, model,
  host, session, and label actually used for one attempt, the source
  that chose that runtime (`dispatch`, `fallback`, `retry`, `review`,
  or `continuation`), and timestamps. An attempt in `run-state.json`
  (AS-82) carries the same attribution, so run history and profile
  history describe the same worker without either being rewritten.

  Profile data is descriptive only. A profile stores no credentials,
  tool access, or approval state, and `authorization/1` returns the
  same controller policy for every name, role, and identity. Execution
  identity and authorization stay with the controller and harness
  adapters (AS-58); changing a profile cannot grant anything.
  """

  @worker_id ~r/\Aworker-[0-9a-f]{16}\z/
  @assignment_id ~r/\Aassignment-[0-9a-f]{16}\z/
  @roles ~w(worker reviewer)
  @sources ~w(dispatch fallback retry review continuation)
  @runtime_keys ~w(provider harness model host session_id label effort)
  @assignment_keys @runtime_keys ++
                     ["assignment_id", "source", "assigned_at", "started_at", "ended_at"]
  @identifiers ~w(provider harness model host session_id)
  @sensitive_key ~r/(credential|token|secret|password|api[_-]?key|authorization|tool|permission|approval)/i

  @doc "Roles a profile may describe."
  def roles, do: @roles

  @doc "Sources that may choose a runtime assignment."
  def sources, do: @sources

  @doc "Runtime fields an assignment may carry."
  def runtime_keys, do: @runtime_keys

  @doc """
  Build (but do not save) a profile for `name` and `role`. `opts` may
  carry `:worker_id` and `:now`. Returns `{:ok, profile}` or
  `{:error, :invalid_name | :invalid_role | :invalid_worker_id}`.
  """
  def new(name, role, opts \\ []) do
    cond do
      not valid_name?(name) ->
        {:error, :invalid_name}

      role not in @roles ->
        {:error, :invalid_role}

      not is_nil(Keyword.get(opts, :worker_id)) and
          not valid_worker_id?(Keyword.get(opts, :worker_id)) ->
        {:error, :invalid_worker_id}

      true ->
        now = iso(Keyword.get(opts, :now))

        {:ok,
         %{
           "schema_version" => 1,
           "worker_id" => Keyword.get(opts, :worker_id) || generate_id("worker"),
           "name" => String.trim(name),
           "role" => role,
           "assignments" => [],
           "created_at" => now,
           "updated_at" => now
         }}
    end
  end

  @doc "Build and raise on invalid input."
  def new!(name, role, opts \\ []) do
    case new(name, role, opts) do
      {:ok, profile} -> profile
      {:error, reason} -> raise "invalid worker profile: #{reason}"
    end
  end

  @doc "Whether `profile` is a structurally valid schema-v1 profile."
  def valid?(profile) when is_map(profile) do
    profile["schema_version"] == 1 and valid_worker_id?(profile["worker_id"]) and
      valid_name?(profile["name"]) and profile["role"] in @roles and
      is_list(profile["assignments"]) and Enum.all?(profile["assignments"], &assignment_valid?/1) and
      timestamp?(profile["created_at"]) and timestamp?(profile["updated_at"])
  end

  def valid?(_), do: false

  @doc """
  Append a runtime assignment to `profile`. `runtime` is a string-keyed
  map carrying at least one of `provider`, `harness`, `model`, `host`,
  or `session_id`. Unknown or access-bearing keys are rejected. `opts`
  may carry `:source` (default `"dispatch"`), `:assignment_id`, `:now`,
  and `:started_at`. Replaying an existing assignment ID with the same
  runtime, source, and optional start time is idempotent; conflicting
  reuse is rejected. The profile's identity, name, and role are unchanged.
  """
  def assign(profile, runtime, opts \\ []) do
    cond do
      not valid?(profile) ->
        {:error, :invalid_profile}

      not is_map(runtime) ->
        {:error, :invalid_runtime}

      not Enum.all?(Map.keys(runtime), &is_binary/1) ->
        {:error, :invalid_runtime}

      Enum.any?(Map.keys(runtime), &sensitive_key?/1) ->
        {:error, :access_field_not_allowed}

      Map.keys(runtime) -- @runtime_keys != [] ->
        {:error, :unknown_runtime_field}

      not Enum.any?(@identifiers, &(is_binary(runtime[&1]) and runtime[&1] != "")) ->
        {:error, :invalid_runtime}

      Enum.any?(runtime, fn {_key, value} -> not is_binary(value) or value == "" end) ->
        {:error, :invalid_runtime}

      Keyword.get(opts, :source, "dispatch") not in @sources ->
        {:error, :invalid_source}

      not is_nil(Keyword.get(opts, :assignment_id)) and
          not Regex.match?(@assignment_id, Keyword.get(opts, :assignment_id)) ->
        {:error, :invalid_assignment_id}

      Enum.any?(
        profile["assignments"],
        &(&1["assignment_id"] == Keyword.get(opts, :assignment_id))
      ) ->
        previous =
          Enum.find(
            profile["assignments"],
            &(&1["assignment_id"] == Keyword.get(opts, :assignment_id))
          )

        same_start =
          case Keyword.get(opts, :started_at) do
            nil -> true
            started_at -> previous["started_at"] == iso(started_at)
          end

        if Map.take(previous, @runtime_keys) == runtime and
             previous["source"] == Keyword.get(opts, :source, "dispatch") and same_start,
           do: {:ok, profile},
           else: {:error, :assignment_conflict}

      true ->
        assignment = %{
          "assignment_id" => Keyword.get(opts, :assignment_id) || generate_id("assignment"),
          "source" => Keyword.get(opts, :source, "dispatch"),
          "assigned_at" => iso(Keyword.get(opts, :now))
        }

        assignment =
          assignment
          |> Map.merge(Map.take(runtime, @runtime_keys))
          |> then(fn assignment ->
            if started_at = Keyword.get(opts, :started_at),
              do: Map.put(assignment, "started_at", iso(started_at)),
              else: assignment
          end)

        {:ok,
         profile
         |> Map.put("assignments", profile["assignments"] ++ [assignment])
         |> Map.put("updated_at", iso(Keyword.get(opts, :now)))}
    end
  end

  @doc "Record `ended_at` for the assignment with `assignment_id`."
  def end_assignment(profile, assignment_id, opts \\ []) do
    cond do
      not valid?(profile) ->
        {:error, :invalid_profile}

      not Enum.any?(profile["assignments"], &(&1["assignment_id"] == assignment_id)) ->
        {:error, :unknown_assignment}

      Enum.any?(
        profile["assignments"],
        &(&1["assignment_id"] == assignment_id and Map.has_key?(&1, "ended_at"))
      ) ->
        {:error, :already_ended}

      true ->
        ended_at = iso(Keyword.get(opts, :now))

        assignments =
          Enum.map(profile["assignments"], fn assignment ->
            if assignment["assignment_id"] == assignment_id,
              do: Map.put(assignment, "ended_at", ended_at),
              else: assignment
          end)

        {:ok, profile |> Map.put("assignments", assignments) |> Map.put("updated_at", ended_at)}
    end
  end

  @doc """
  Change only the descriptive `name` and/or `role` of `profile`. Any
  other key (credentials, tool access, approval, runtime detail, or the
  `worker_id` itself) is rejected, so a profile edit can never change
  what the worker may do. Identity, assignments, and `created_at` are
  preserved.
  """
  def update_profile(profile, changes, opts \\ [])

  def update_profile(profile, changes, opts) when is_map(changes) do
    cond do
      not valid?(profile) ->
        {:error, :invalid_profile}

      changes == %{} ->
        {:error, :no_changes}

      not Enum.all?(Map.keys(changes), &is_binary/1) or
          Map.keys(changes) -- ["name", "role"] != [] ->
        {:error, :descriptive_fields_only}

      Map.has_key?(changes, "name") and not valid_name?(changes["name"]) ->
        {:error, :invalid_name}

      Map.has_key?(changes, "role") and changes["role"] not in @roles ->
        {:error, :invalid_role}

      true ->
        updated =
          profile
          |> Map.put("updated_at", iso(Keyword.get(opts, :now)))

        updated =
          if Map.has_key?(changes, "name"),
            do: Map.put(updated, "name", String.trim(changes["name"])),
            else: updated

        updated =
          if Map.has_key?(changes, "role"),
            do: Map.put(updated, "role", changes["role"]),
            else: updated

        {:ok, updated}
    end
  end

  def update_profile(_, _, _), do: {:error, :invalid_changes}

  @doc "The profile's runtime assignments, in recording order."
  def assignments(profile) when is_map(profile), do: profile["assignments"] || []
  def assignments(_), do: []

  @doc """
  Saved attribution record for `profile`: logical `worker_id`, `name`,
  and `role`, plus the assignment with `assignment_id` when given.
  """
  def attribution(profile, assignment_id \\ nil) do
    cond do
      not valid?(profile) ->
        {:error, :invalid_profile}

      not is_nil(assignment_id) and
          not Enum.any?(profile["assignments"], &(&1["assignment_id"] == assignment_id)) ->
        {:error, :unknown_assignment}

      true ->
        record = %{
          "schema_version" => 1,
          "worker_id" => profile["worker_id"],
          "name" => profile["name"],
          "role" => profile["role"]
        }

        if assignment_id,
          do:
            {:ok,
             Map.put(
               record,
               "assignment",
               Enum.find(profile["assignments"], &(&1["assignment_id"] == assignment_id))
             )},
          else: {:ok, record}
    end
  end

  @doc """
  Attribution record shaped for a `run-state.json` attempt's `"worker"`
  field. The attempt keeps the same logical `worker_id` even when its
  runtime assignment differs from earlier attempts.
  """
  def attempt_attribution(profile, assignment_id) do
    case attribution(profile, assignment_id) do
      {:ok, record} -> {:ok, Map.delete(record, "schema_version")}
      error -> error
    end
  end

  @doc "One-line display of a profile's logical identity."
  def display(profile) when is_map(profile) do
    "#{profile["worker_id"]} (#{profile["name"]}, #{profile["role"]})"
  end

  @doc """
  The authorization policy that applies to every worker. It is a fixed
  controller policy, deliberately independent of the profile argument:
  credentials stay with the controller, tool access stays with the
  harness sandbox, and approval is always required. Renaming, re-roling,
  or re-identifying a profile cannot change this result.
  """
  def authorization(_profile) do
    %{
      "credentials" => "controller_only",
      "tool_access" => "harness_sandbox_default",
      "approval_required" => true,
      "source" => "controller_policy_not_profile"
    }
  end

  @doc "Path of `worker_id`'s durable profile under `dir`."
  def store_path(dir, worker_id) when is_binary(dir) and is_binary(worker_id) do
    unless valid_worker_id?(worker_id), do: raise("invalid worker_id")
    Path.join([dir, "workers", worker_id <> ".json"])
  end

  @doc """
  Durably save `profile` under `dir` (atomic rename, mode `0600`).
  Controller-owned: workers never write profile files.
  """
  def save!(dir, profile) do
    unless valid?(profile), do: raise("refusing to save invalid worker profile")

    path = store_path(dir, profile["worker_id"])
    File.mkdir_p!(Path.dirname(path))
    File.chmod!(Path.dirname(path), 0o700)

    temporary = path <> "." <> Base.encode16(:crypto.strong_rand_bytes(6))

    try do
      File.open!(temporary, [:write, :exclusive, :binary], fn file ->
        File.chmod!(temporary, 0o600)
        :ok = IO.binwrite(file, JSON.encode!(profile))
        :ok = :file.sync(file)
      end)

      File.rename!(temporary, path)
    after
      File.rm(temporary)
    end

    profile
  end

  @doc "Load `worker_id`'s profile from `dir`, or `:error` when absent or invalid."
  def load(dir, worker_id) do
    if is_binary(dir) and valid_worker_id?(worker_id) do
      case File.read(store_path(dir, worker_id)) do
        {:ok, body} ->
          case JSON.decode(body) do
            {:ok, profile} -> if valid?(profile), do: {:ok, profile}, else: :error
            _ -> :error
          end

        _ ->
          :error
      end
    else
      :error
    end
  end

  @doc "Build and durably save a new profile; refuses to overwrite an existing one."
  def create!(dir, name, role, opts \\ []) do
    profile = new!(name, role, opts)

    if File.lstat(store_path(dir, profile["worker_id"])) != {:error, :enoent},
      do: raise("worker profile already exists; preserve and reconcile it")

    save!(dir, profile)
  end

  @doc "Load, assign a runtime, and durably save; returns `{:ok, profile}` or `{:error, reason}`."
  def record_assignment!(dir, worker_id, runtime, opts \\ []) do
    case load(dir, worker_id) do
      {:ok, profile} ->
        case assign(profile, runtime, opts) do
          {:ok, profile} -> {:ok, save!(dir, profile)}
          error -> error
        end

      :error ->
        {:error, :no_profile}
    end
  end

  @doc "Load, apply descriptive changes, and durably save; returns `{:ok, profile}` or `{:error, reason}`."
  def update!(dir, worker_id, changes, opts \\ []) do
    case load(dir, worker_id) do
      {:ok, profile} ->
        case update_profile(profile, changes, opts) do
          {:ok, profile} -> {:ok, save!(dir, profile)}
          error -> error
        end

      :error ->
        {:error, :no_profile}
    end
  end

  defp assignment_valid?(assignment) when is_map(assignment) do
    Map.keys(assignment) -- @assignment_keys == [] and
      Regex.match?(@assignment_id, assignment["assignment_id"] || "") and
      assignment["source"] in @sources and timestamp?(assignment["assigned_at"]) and
      Enum.any?(@identifiers, &(is_binary(assignment[&1]) and assignment[&1] != "")) and
      Enum.all?(assignment, fn {_key, value} -> is_binary(value) end) and
      (not Map.has_key?(assignment, "started_at") or timestamp?(assignment["started_at"])) and
      (not Map.has_key?(assignment, "ended_at") or timestamp?(assignment["ended_at"]))
  end

  defp assignment_valid?(_), do: false

  defp valid_worker_id?(value), do: is_binary(value) and Regex.match?(@worker_id, value)

  defp valid_name?(name),
    do:
      is_binary(name) and String.trim(name) != "" and String.length(String.trim(name)) <= 80 and
        not Regex.match?(~r/[\x00-\x1f\x7f]/, name)

  defp sensitive_key?(key), do: Regex.match?(@sensitive_key, key)

  defp generate_id(prefix),
    do: prefix <> "-" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))

  defp timestamp?(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, _datetime, _offset} -> true
      _ -> false
    end
  end

  defp timestamp?(_), do: false

  defp iso(nil), do: DateTime.to_iso8601(DateTime.utc_now())
  defp iso(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp iso(value) when is_binary(value), do: value
  defp iso(_), do: DateTime.to_iso8601(DateTime.utc_now())
end
