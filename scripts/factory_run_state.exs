defmodule FactoryRunState do
  @moduledoc """
  Durable, controller-owned run/attempt state (ADR 0012).

  `run.json` stays the write-once dispatch record that worker continuation
  binds to. This module owns the separate `run-state.json` in the same run
  directory: the smallest record that supports recovery and provenance.
  The controller writes it atomically (temporary file in the same
  directory, fsync, rename, mode 0600); workers never write it, and the
  console only reads it.

  Lifecycle (stored as strings):

      claimed -> running -> delivering -> review_ready
                    |  \\-> parked | failed | interrupted | uncertain

  `interrupted` (worker/controller stopped with no confirmed outcome) and
  `uncertain` (external state could not be confirmed, base moved, or an
  external write has an intent but no recorded outcome) never auto-retry:
  a retry is a new attempt recorded against the same run, and an external
  write recorded here is never repeated automatically.

  A transition that names a `claim_id` is fenced: when the stored claim
  differs, the change is rejected as `:stale_claim` and nothing is saved.
  """

  @statuses ~w(claimed running delivering review_ready parked failed interrupted uncertain)

  @transitions %{
    "claimed" => ~w(running interrupted uncertain),
    "running" => ~w(delivering parked failed interrupted uncertain),
    "delivering" => ~w(review_ready parked failed interrupted uncertain),
    "interrupted" => ~w(running uncertain parked),
    "uncertain" => ~w(running delivering parked failed interrupted),
    "parked" => ~w(running uncertain),
    "failed" => ~w(running uncertain),
    "review_ready" => ~w(uncertain parked)
  }

  @doc "All lifecycle statuses."
  def statuses, do: @statuses

  @doc """
  Build (but do not save) the initial state for a run created from a
  `run.json` record. `opts` may carry `:claim_id` and `:now`.
  """
  def new(run_dir, record, opts \\ []) when is_binary(run_dir) and is_map(record) do
    unless is_binary(record["issue_id"]) and record["issue_id"] != "" and
             is_binary(record["issue_key"]) and Regex.match?(~r/^AS-\d+$/, record["issue_key"]) and
             is_binary(record["base_sha"]) and
             Regex.match?(~r/^[0-9a-f]{40}$/, record["base_sha"]) do
      raise "run-state requires issue_id, issue_key (AS-<n>) and a 40-hex base_sha"
    end

    %{
      "schema_version" => 1,
      "run_id" => Path.basename(String.trim_trailing(run_dir, "/")),
      "issue_id" => record["issue_id"],
      "issue_key" => record["issue_key"],
      "repo" => record["repo"],
      "base" => record["base"],
      "base_sha" => record["base_sha"],
      "status" => "claimed",
      "claim_id" => Keyword.get(opts, :claim_id),
      "attempts" => [],
      "external" => %{},
      "pending_external_writes" => [],
      "quest" => nil,
      "migration" => nil,
      "created_at" => iso(Keyword.get(opts, :now)),
      "updated_at" => iso(Keyword.get(opts, :now))
    }
  end

  @doc "Create and durably save initial state; refuses to overwrite an existing file."
  def create!(run_dir, record, opts \\ []) do
    state = new(run_dir, record, opts)

    case File.lstat(path(run_dir)) do
      {:error, :enoent} ->
        save!(run_dir, state)

      _ ->
        raise "run-state.json already exists; preserve and reconcile it"
    end
  end

  @doc "Load and validate `run-state.json`, returning `:error` when absent or invalid."
  def load(run_dir) do
    case File.read(path(run_dir)) do
      {:ok, body} ->
        case JSON.decode(body) do
          {:ok, state} -> if valid?(state), do: {:ok, state}, else: :error
          _ -> :error
        end

      _ ->
        :error
    end
  end

  @doc "Atomically save a state, refusing to persist an invalid one."
  def save!(run_dir, state) do
    unless valid?(state), do: raise("refusing to save invalid run-state")

    temporary = path(run_dir) <> "." <> Base.encode16(:crypto.strong_rand_bytes(6))

    try do
      File.open!(temporary, [:write, :exclusive, :binary], fn file ->
        File.chmod!(temporary, 0o600)
        :ok = IO.binwrite(file, JSON.encode!(state))
        :ok = :file.sync(file)
      end)

      File.rename!(temporary, path(run_dir))
    after
      File.rm(temporary)
    end

    state
  end

  @doc "Whether a decoded map is a valid schema-v1 state."
  def valid?(state) when is_map(state) do
    state["schema_version"] == 1 and is_binary(state["run_id"]) and
      is_binary(state["issue_id"]) and is_binary(state["issue_key"]) and
      is_binary(state["base_sha"]) and state["status"] in @statuses and
      is_list(state["attempts"]) and is_list(state["pending_external_writes"]) and
      is_map(state["external"]) and attempts_valid?(state["attempts"]) and
      quest_valid?(state["quest"])
  end

  def valid?(_), do: false

  @doc """
  Move `state` to `to_status` (string or atom). `opts[:claim_id]` fences
  the change against the stored claim. Returns `{:ok, state}` or
  `{:error, :stale_claim | :invalid_transition}`.
  """
  def transition(state, to, opts \\ []) do
    to = to |> to_string() |> then(&String.downcase/1)

    cond do
      not valid?(state) -> {:error, :invalid}
      to not in @transitions[state["status"]] -> {:error, :invalid_transition}
      stale_claim?(state, opts) -> {:error, :stale_claim}
      true -> {:ok, touch(state, %{"status" => to, "updated_at" => iso(Keyword.get(opts, :now))})}
    end
  end

  @doc """
  Append the next attempt and move to `running`. The attempt's `base_sha`
  must equal the run's recorded base; a moved base is rejected, never
  silently adopted.
  """
  def record_attempt(state, attempt, opts \\ []) do
    number = length(state["attempts"]) + 1

    cond do
      not valid?(state) ->
        {:error, :invalid}

      stale_claim?(state, opts) ->
        {:error, :stale_claim}

      not is_map(attempt) or attempt["base_sha"] != state["base_sha"] ->
        {:error, :base_mismatch}

      Map.has_key?(attempt, "worker") and not worker_attribution_valid?(attempt["worker"]) ->
        {:error, :invalid_worker}

      Enum.any?(state["attempts"], &(&1["status"] == "running")) ->
        {:error, :attempt_open}

      true ->
        attempt =
          attempt
          |> Map.put("attempt", number)
          |> Map.put_new("status", "running")
          |> Map.put_new("started_at", iso(Keyword.get(opts, :now)))

        {:ok,
         state
         |> touch(%{
           "attempts" => state["attempts"] ++ [attempt],
           "status" => "running",
           "updated_at" => iso(Keyword.get(opts, :now))
         })}
    end
  end

  @doc """
  Finish the latest open attempt with `outcome` in
  `finished | blocked | failed | interrupted`. `finished` moves to
  `delivering`; the others map to `parked`, `failed`, `interrupted`.
  """
  def finish_attempt(state, outcome, opts \\ [])
      when outcome in ["finished", "blocked", "failed", "interrupted"] do
    if stale_claim?(state, opts) do
      {:error, :stale_claim}
    else
      finish_open_attempt(state, outcome, opts)
    end
  end

  defp finish_open_attempt(state, outcome, opts) do
    case List.last(state["attempts"] || []) do
      %{"status" => "running"} = attempt ->
        ended =
          attempt
          |> Map.put("status", outcome)
          |> Map.put("ended_at", iso(Keyword.get(opts, :now)))

        target = %{
          "finished" => "delivering",
          "blocked" => "parked",
          "failed" => "failed",
          "interrupted" => "interrupted"
        }

        {:ok,
         touch(state, %{
           "attempts" => List.replace_at(state["attempts"], -1, ended),
           "status" => target[outcome],
           "updated_at" => iso(Keyword.get(opts, :now))
         })}

      _ ->
        {:error, :no_open_attempt}
    end
  end

  @doc """
  Record intent for an external write (`key`, `kind`) before it happens.
  A key already recorded is never recorded twice: the caller must
  reconcile instead of retrying.
  """
  def begin_external_write(state, key, kind, opts \\ []) do
    cond do
      not is_binary(key) or key == "" or not is_binary(kind) ->
        {:error, :invalid}

      Enum.any?(state["pending_external_writes"], &(&1["key"] == key)) ->
        {:error, :already_recorded}

      true ->
        write = %{
          "key" => key,
          "kind" => kind,
          "started_at" => iso(Keyword.get(opts, :now)),
          "outcome" => nil
        }

        {:ok,
         touch(state, %{
           "pending_external_writes" => state["pending_external_writes"] ++ [write],
           "updated_at" => iso(Keyword.get(opts, :now))
         })}
    end
  end

  @doc "Record the confirmed outcome of a pending external write."
  def complete_external_write(state, key, result, opts \\ []) do
    case Enum.find(state["pending_external_writes"], &(&1["key"] == key)) do
      nil ->
        {:error, :unknown_write}

      write ->
        completed = Map.merge(write, result)

        {:ok,
         touch(state, %{
           "pending_external_writes" =>
             Enum.reject(state["pending_external_writes"], &(&1["key"] == key)),
           "external" => Map.put(state["external"], key, completed),
           "updated_at" => iso(Keyword.get(opts, :now))
         })}
    end
  end

  @doc """
  Reconcile against freshly observed external facts (string-keyed map:
  `linear_status`, `pr_state`, `base_sha`, `head_sha`, `branch_exists`,
  `worker_outcome`, `claim_id`). Stores the observation and derives a
  status without dispatching or repeating any external write. Unknown
  facts, a moved base, or a pending write yield `uncertain`; a running
  attempt with no confirmed worker outcome yields `interrupted`.
  """
  def reconcile(state, observation) when is_map(observation) do
    cond do
      not valid?(state) ->
        {:error, :invalid}

      stale_claim?(state, observation) ->
        {:error, :stale_claim}

      true ->
        updated =
          state
          |> touch(%{
            "external" => observation,
            "reconciled_at" => iso(observation["observed_at"]) || iso(nil)
          })
          |> Map.put("status", reconciled_status(state, observation))

        {:ok, updated}
    end
  end

  defp reconciled_status(state, observation) do
    cond do
      state["pending_external_writes"] != [] ->
        "uncertain"

      observation["base_sha"] != nil and observation["base_sha"] != state["base_sha"] ->
        "uncertain"

      observation["pr_state"] in [nil, ""] and observation["linear_status"] in [nil, ""] ->
        "uncertain"

      observation["pr_state"] in [nil, ""] ->
        "uncertain"

      observation["linear_status"] in [nil, ""] ->
        "uncertain"

      observation["pr_state"] == "open" and observation["linear_status"] == "In Review" ->
        "review_ready"

      observation["pr_state"] == "closed" ->
        "parked"

      observation["worker_outcome"] in [nil, "interrupted"] and
          List.last(state["attempts"] || []) |> then(&(&1 && &1["status"] == "running")) ->
        "interrupted"

      true ->
        state["status"]
    end
  end

  @doc """
  Migrate a legacy run directory (only `run.json`, optional `report.json`)
  to schema-v1 state. Idempotent: an existing valid state is returned
  unchanged. Legacy reports carry no structured evidence, so `ready`
  becomes `uncertain` and a missing report becomes `interrupted`; the
  migration is recorded on the state. Rollback is removing
  `run-state.json`: readers fall back to the legacy files.
  """
  def migrate!(run_dir) do
    case load(run_dir) do
      {:ok, state} ->
        state

      :error ->
        record = read_json!(Path.join(run_dir, "run.json"))

        report =
          case read_json(Path.join(run_dir, "report.json")) do
            {:ok, value} when is_map(value) -> value
            _ -> nil
          end

        status =
          case report do
            %{"status" => "blocked"} -> "parked"
            %{"status" => s} when s in ["failed", "error"] -> "failed"
            %{"status" => _} -> "uncertain"
            _ -> "interrupted"
          end

        new(run_dir, record)
        |> Map.put("status", status)
        |> Map.put("migration", "legacy_run_json_no_attempt")
        |> then(&save!(run_dir, &1))
    end
  end

  defp quest_valid?(nil), do: true

  defp quest_valid?(%{
         "schema_version" => 1,
         "outcome" => outcome,
         "observations" => observations,
         "status" => status
       })
       when is_map(outcome) and is_list(observations) and status in ["unverified", "verified"],
       do: true

  defp quest_valid?(_), do: false

  defp attempts_valid?([]), do: true

  defp attempts_valid?(attempts),
    do:
      Enum.with_index(attempts, 1)
      |> Enum.all?(fn {a, i} ->
        is_map(a) and a["attempt"] == i and is_binary(a["base_sha"]) and
          (not Map.has_key?(a, "worker") or worker_attribution_valid?(a["worker"]))
      end)

  # Optional AS-110 attribution on an attempt: descriptive logical-worker
  # identity plus one runtime assignment. It carries no credentials, tool
  # access, or approval state, so a profile edit cannot grant anything.
  defp worker_attribution_valid?(
         %{
           "worker_id" => worker_id,
           "name" => name,
           "role" => role
         } = attribution
       ) do
    Map.keys(attribution) -- ["worker_id", "name", "role", "assignment"] == [] and
      Regex.match?(~r/\Aworker-[0-9a-f]{16}\z/, worker_id || "") and
      is_binary(name) and name != "" and is_binary(role) and role != "" and
      (not Map.has_key?(attribution, "assignment") or
         worker_assignment_valid?(attribution["assignment"]))
  end

  defp worker_attribution_valid?(_), do: false

  defp worker_assignment_valid?(
         %{"assignment_id" => id, "source" => source, "assigned_at" => at} = assignment
       ) do
    Map.keys(assignment) --
      ~w(provider harness model host session_id label effort assignment_id source assigned_at started_at ended_at) ==
      [] and
      Regex.match?(~r/\Aassignment-[0-9a-f]{16}\z/, id || "") and
      source in ~w(dispatch fallback retry review continuation) and is_binary(at) and at != "" and
      Enum.any?(~w(provider harness model host session_id), fn key ->
        is_binary(assignment[key]) and assignment[key] != ""
      end) and
      Enum.all?(assignment, fn {_key, value} -> is_binary(value) end)
  end

  defp worker_assignment_valid?(_), do: false

  defp stale_claim?(%{"claim_id" => stored}, opts) when is_binary(stored) do
    case fetch_claim(opts) do
      nil -> false
      claim -> claim != stored
    end
  end

  defp stale_claim?(_, _), do: false

  defp fetch_claim(%{} = observation), do: Map.get(observation, "claim_id")
  defp fetch_claim(opts) when is_list(opts), do: Keyword.get(opts, :claim_id)
  defp fetch_claim(_), do: nil

  defp touch(state, changes), do: Map.merge(state, changes)

  defp path(run_dir), do: Path.join(run_dir, "run-state.json")

  defp iso(nil), do: DateTime.to_iso8601(DateTime.utc_now())
  defp iso(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp iso(value) when is_binary(value), do: value
  defp iso(_), do: DateTime.to_iso8601(DateTime.utc_now())

  defp read_json!(path) do
    case read_json(path) do
      {:ok, value} when is_map(value) -> value
      _ -> raise("missing or invalid legacy record: #{path}")
    end
  end

  defp read_json(path) do
    case File.read(path) do
      {:ok, body} -> JSON.decode(body)
      _ -> :error
    end
  end
end
