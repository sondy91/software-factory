unless Code.ensure_loaded?(FactoryRunState),
  do: Code.require_file("factory_run_state.exs", __DIR__)

unless Code.ensure_loaded?(FactoryQuest),
  do: Code.require_file("factory_quest.exs", __DIR__)

defmodule FactoryQuestRecord do
  @moduledoc """
  Operator-only quest recording (AS-184).

  The reducer in `FactoryQuest` already enforces trust rules; this module
  is the only path that builds its inputs from an operator-supplied spec
  and an explicit operator identity. Workers have no entry point here:
  criterion acceptance is always recorded as `factory_host` /
  `human_operator`, never as a worker assertion, and the occurrence key
  is deterministic so re-running the same decision is a duplicate, not
  a second acceptance.

  A quest spec is a JSON file supplied by the operator:

      {"issue_id": "...", "criteria_revision": "...",
       "required_criteria": ["..."], "policy_version": "...",
       "repository_id": "123456", "pr_number": 42, "base_ref": "main",
       "candidate_sha": "<40 hex>", "required_checks": [{"workflow": "...", "job": "..."}]}

  The spec's `issue_id` must match the selected run; the outcome id is
  derived as `linear:<issue_id>`.
  """

  @spec_keys ~w(issue_id criteria_revision required_criteria policy_version repository_id pr_number base_ref candidate_sha required_checks)

  def load_spec!(path) do
    case File.read(path) do
      {:ok, body} ->
        case JSON.decode(body) do
          {:ok, spec} when is_map(spec) -> spec
          _ -> raise "Quest spec is not a JSON object: #{path}"
        end

      _ ->
        raise "Cannot read quest spec: #{path}"
    end
  end

  def outcome_from_spec!(spec, run_dir) do
    state =
      case FactoryRunState.load(run_dir) do
        {:ok, state} -> state
        :error -> raise("run-state.json missing or invalid; select a run first")
      end

    unless Map.keys(spec) -- @spec_keys == [] and spec["issue_id"] == state["issue_id"],
      do: raise("Quest spec must match the selected run and use only known fields")

    outcome =
      Map.take(spec, @spec_keys -- ["issue_id"])
      |> Map.put("id", "linear:" <> state["issue_id"])

    case FactoryQuest.new(outcome) do
      {:ok, _quest} -> outcome
      {:error, reason} -> raise "Invalid quest spec: #{reason}"
    end
  end

  @doc "Attach the quest for `spec` to `run_dir`; idempotent for the same outcome."
  def attach!(run_dir, spec_path) do
    outcome = outcome_from_spec!(load_spec!(spec_path), run_dir)
    FactoryQuest.attach!(run_dir, outcome)
  end

  @doc """
  Record a human operator's acceptance of the candidate for `run_dir`.
  Like criterion acceptance, this is `factory_host` / `human_operator`
  evidence only; workers cannot accept reviews. Re-issuing the same
  decision is a duplicate, not a second acceptance.
  """
  def review!(run_dir, operator, opts \\ []) do
    unless is_binary(operator) and operator != "" and
             not String.starts_with?(operator, ["worker:", "worker-"]),
           do: raise("Review acceptance requires an explicit operator identity")

    case FactoryQuest.quest(run_dir) do
      :error ->
        {:error, :no_quest}

      {:ok, quest} ->
        outcome = quest["outcome"]
        occurrence = "review:#{outcome["id"]}:#{outcome["criteria_revision"]}"

        if Enum.any?(quest["observations"] || [], &(&1["occurrence_key"] == occurrence)) do
          {:ok, load_state!(run_dir), :duplicate}
        else
          now = DateTime.utc_now() |> DateTime.to_iso8601()

          observation = %{
            "schema_version" => 1,
            "outcome_id" => outcome["id"],
            "run_id" => "run:#{Path.basename(run_dir)}",
            "attempt_id" => last_attempt(run_dir),
            "candidate_sha" => outcome["candidate_sha"],
            "policy_version" => outcome["policy_version"],
            "event_id" => occurrence,
            "kind" => "review.accepted",
            "source" => "factory_host",
            "occurrence_key" => occurrence,
            "occurred_at" => now,
            "recorded_at" => now,
            "verifier" => %{"kind" => "human_operator", "id" => operator},
            "evidence" => [
              %{
                "kind" => "candidate_review",
                "id" => occurrence,
                "criteria_revision" => outcome["criteria_revision"],
                "decision" => "accepted"
              }
            ]
          }

          FactoryQuest.record!(run_dir, observation, opts)
        end
    end
  end

  @doc """
  Record one operator criterion decision for `run_dir`. `operator` is the
  explicit operator identity (for example `operator:austin`); it must not
  be a worker identity. Returns `{:ok, state, effect}`.
  """
  def accept_criterion!(run_dir, criterion_id, operator, opts \\ []) do
    unless is_binary(operator) and operator != "" and
             not String.starts_with?(operator, ["worker:", "worker-"]),
           do: raise("Criterion acceptance requires an explicit operator identity")

    case FactoryQuest.quest(run_dir) do
      :error ->
        {:error, :no_quest}

      {:ok, quest} ->
        outcome = quest["outcome"]

        if criterion_id not in (outcome["required_criteria"] || []) do
          {:error, :unknown_criterion}
        else
          state =
            case FactoryRunState.load(run_dir) do
              {:ok, state} -> state
              :error -> raise("run-state.json missing or invalid; preserve the run and reconcile")
            end

          attempt =
            case List.last(state["attempts"] || []) do
              %{"attempt" => number} -> "attempt:#{number}"
              _ -> "attempt:unrecorded"
            end

          occurrence =
            "criterion:#{outcome["id"]}:#{criterion_id}:#{outcome["criteria_revision"]}"

          # Re-issuing the same decision is a duplicate, never a conflict:
          # do not re-record it with a fresh timestamp.
          if Enum.any?(quest["observations"] || [], &(&1["occurrence_key"] == occurrence)) do
            {:ok, state, :duplicate}
          else
            now = DateTime.utc_now() |> DateTime.to_iso8601()

            observation = %{
              "schema_version" => 1,
              "outcome_id" => outcome["id"],
              "run_id" => "run:#{Path.basename(run_dir)}",
              "attempt_id" => attempt,
              "candidate_sha" => outcome["candidate_sha"],
              "policy_version" => outcome["policy_version"],
              "event_id" => occurrence,
              "kind" => "criterion.accepted",
              "source" => "factory_host",
              "occurrence_key" => occurrence,
              "occurred_at" => now,
              "recorded_at" => now,
              "verifier" => %{"kind" => "human_operator", "id" => operator},
              "evidence" => [
                %{
                  "kind" => "criterion_decision",
                  "id" => occurrence,
                  "criterion_id" => criterion_id,
                  "criteria_revision" => outcome["criteria_revision"]
                }
              ]
            }

            FactoryQuest.record!(run_dir, observation, opts)
          end
        end
    end
  end

  @doc """
  Record a human operator's reopen or revert decision for `run_dir`.
  Corrections are `factory_host` / `human_operator` evidence only and
  supersede earlier facts in the reducer. Re-issuing the same decision
  for the same criteria revision is a duplicate.
  """
  def correction!(run_dir, decision, operator, opts \\ [])
      when decision in ["reopened", "reverted"] do
    unless is_binary(operator) and operator != "" and
             not String.starts_with?(operator, ["worker:", "worker-"]),
           do: raise("Quest corrections require an explicit operator identity")

    case FactoryQuest.quest(run_dir) do
      :error ->
        {:error, :no_quest}

      {:ok, quest} ->
        outcome = quest["outcome"]
        kind = "outcome." <> decision
        occurrence = "correction:#{outcome["id"]}:#{decision}:#{outcome["criteria_revision"]}"

        if Enum.any?(quest["observations"] || [], &(&1["occurrence_key"] == occurrence)) do
          {:ok, load_state!(run_dir), :duplicate}
        else
          now = DateTime.utc_now() |> DateTime.to_iso8601()

          observation = %{
            "schema_version" => 1,
            "outcome_id" => outcome["id"],
            "run_id" => "run:#{Path.basename(run_dir)}",
            "attempt_id" => last_attempt(run_dir),
            "candidate_sha" => outcome["candidate_sha"],
            "policy_version" => outcome["policy_version"],
            "event_id" => occurrence,
            "kind" => kind,
            "source" => "factory_host",
            "occurrence_key" => occurrence,
            "occurred_at" => now,
            "recorded_at" => now,
            "verifier" => %{"kind" => "human_operator", "id" => operator},
            "evidence" => [
              %{
                "kind" => "outcome_correction",
                "id" => occurrence,
                "criteria_revision" => outcome["criteria_revision"],
                "decision" => decision
              }
            ]
          }

          FactoryQuest.record!(run_dir, observation, opts)
        end
    end
  end

  defp load_state!(run_dir) do
    case FactoryRunState.load(run_dir) do
      {:ok, state} -> state
      :error -> raise("run-state.json missing or invalid; preserve the run and reconcile")
    end
  end

  defp last_attempt(run_dir) do
    case List.last(load_state!(run_dir)["attempts"] || []) do
      %{"attempt" => number} -> "attempt:#{number}"
      _ -> "attempt:unrecorded"
    end
  end
end
