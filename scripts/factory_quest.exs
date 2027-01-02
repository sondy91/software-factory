defmodule FactoryQuest do
  @moduledoc """
  Quest verification for one explicitly selected Linear issue (AS-109,
  ADR 0004). A quest is the canonical outcome `linear:<issue-uuid>` plus
  the observations accepted for it. The reducer is pure: observations
  are validated against the pinned outcome (exact candidate, criteria
  revision, policy version, repository and PR), duplicates keyed by
  `source` + `occurrence_key` have one effect, and a later-arriving
  older fact never supersedes its successor. Anything incomplete,
  stale, conflicting, or from an untrusted source stays `unverified`.

  Persistence goes through `FactoryRunState`: the quest journal lives
  in `run-state.json` and is saved with its atomic, mode-0600 write, so
  a restart reloads the same journal and replays to the same state.
  """

  @kinds ~w(criterion.accepted check.completed review.accepted merge.observed outcome.reopened outcome.reverted)
  @corrections ~w(outcome.reopened outcome.reverted)
  @sha ~r/^[0-9a-f]{40}$/

  @doc "Build an empty quest for `outcome`, or `{:error, reason}`."
  def new(outcome) do
    case validate_outcome(outcome) do
      :ok ->
        {:ok,
         project(%{
           "schema_version" => 1,
           "outcome" => outcome,
           "observations" => [],
           "conflicts" => [],
           "accepted" => 0,
           "duplicates" => 0,
           "rejected" => 0
         })}

      error ->
        error
    end
  end

  @doc """
  Apply one observation. Returns `{:ok, quest, effect}` with effect in
  `:accepted | :duplicate | :rejected | :conflict`, or `{:error, :invalid}`.
  """
  def apply_observation(quest, observation) when is_map(quest) and is_map(observation) do
    outcome = quest["outcome"]

    cond do
      not valid_quest?(quest) ->
        {:error, :invalid}

      duplicate?(quest, observation) ->
        {:ok, bump(quest, "duplicates"), :duplicate}

      conflict_key?(quest, observation) ->
        conflict = %{
          "source" => observation["source"],
          "occurrence_key" => observation["occurrence_key"]
        }

        quest =
          if conflict in quest["conflicts"],
            do: quest,
            else: Map.update!(quest, "conflicts", &(&1 ++ [conflict]))

        {:ok, project(quest), :conflict}

      true ->
        case validate_observation(outcome, observation) do
          :ok -> accept(quest, observation)
          _reason -> {:ok, bump(quest, "rejected"), :rejected}
        end
    end
  end

  def apply_observation(_, _), do: {:error, :invalid}

  @doc "Fold observations in delivery order; returns the final quest."
  def replay(outcome, observations) do
    with {:ok, quest} <- new(outcome) do
      Enum.reduce_while(observations, {:ok, quest}, fn observation, {:ok, quest} ->
        case apply_observation(quest, observation) do
          {:ok, quest, _effect} -> {:cont, {:ok, quest}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  @doc "Whether `quest` is a structurally valid quest journal."
  def valid_quest?(%{
        "schema_version" => 1,
        "outcome" => outcome,
        "observations" => observations,
        "conflicts" => conflicts,
        "status" => status,
        "accepted" => accepted,
        "duplicates" => duplicates,
        "rejected" => rejected
      })
      when is_map(outcome) and is_list(observations) and is_list(conflicts) and
             status in ["unverified", "verified", "withdrawn"] and
             is_integer(accepted) and is_integer(duplicates) and is_integer(rejected) do
    validate_outcome(outcome) == :ok
  end

  def valid_quest?(_), do: false

  @doc "Attach an empty quest to a run's durable state; returns the saved state."
  def attach!(run_dir, outcome, opts \\ []) do
    case FactoryRunState.load(run_dir) do
      {:ok, state} ->
        cond do
          state["quest"] != nil and state["quest"]["outcome"] == outcome ->
            state

          state["quest"] != nil ->
            raise "run-state already has a quest for a different outcome"

          true ->
            with {:ok, quest} <- new(outcome),
                 :ok <- fence(state, opts) do
              FactoryRunState.save!(run_dir, Map.put(state, "quest", quest))
            else
              {:error, :stale_claim} -> raise "stale claim"
              {:error, reason} -> raise "invalid quest outcome: #{reason}"
            end
        end

      :error ->
        raise "run-state.json missing or invalid; create the run first"
    end
  end

  @doc "Record one observation in the run's durable state; returns `{:ok, state, effect}`."
  def record!(run_dir, observation, opts \\ []) do
    case FactoryRunState.load(run_dir) do
      {:ok, state} ->
        cond do
          state["quest"] == nil ->
            {:error, :no_quest}

          fence(state, opts) != :ok ->
            {:error, :stale_claim}

          true ->
            case apply_observation(state["quest"], observation) do
              {:ok, quest, effect} ->
                {:ok, FactoryRunState.save!(run_dir, Map.put(state, "quest", quest)), effect}

              {:error, reason} ->
                {:error, reason}
            end
        end

      :error ->
        {:error, :no_state}
    end
  end

  @doc "Load the quest journal stored in a run's durable state."
  def quest(run_dir) do
    case FactoryRunState.load(run_dir) do
      {:ok, %{"quest" => quest}} when not is_nil(quest) -> {:ok, quest}
      _ -> :error
    end
  end

  defp fence(%{"claim_id" => stored}, opts) when is_binary(stored) do
    case Keyword.get(opts, :claim_id) do
      nil -> :ok
      claim -> if claim == stored, do: :ok, else: {:error, :stale_claim}
    end
  end

  defp fence(_, _), do: :ok

  defp bump(quest, field), do: project(Map.update!(quest, field, &(&1 + 1)))

  defp duplicate?(quest, observation) do
    Enum.any?(quest["observations"], fn stored ->
      stored["source"] == observation["source"] and
        stored["occurrence_key"] == observation["occurrence_key"] and
        normalize(stored) == normalize(observation)
    end)
  end

  defp conflict_key?(quest, observation) do
    is_binary(observation["source"]) and is_binary(observation["occurrence_key"]) and
      Enum.any?(quest["observations"], fn stored ->
        stored["source"] == observation["source"] and
          stored["occurrence_key"] == observation["occurrence_key"] and
          normalize(stored) != normalize(observation)
      end)
  end

  defp normalize(observation), do: Map.drop(observation, ["event_id", "recorded_at"])

  defp accept(quest, observation) do
    key = fact_key(observation)
    existing = Enum.find(quest["observations"], &(fact_key(&1) == key))

    cond do
      existing != nil and existing["occurred_at"] > observation["occurred_at"] ->
        {:ok, bump(quest, "rejected"), :rejected}

      existing != nil and existing["occurred_at"] == observation["occurred_at"] ->
        {:ok, bump(quest, "rejected"), :rejected}

      true ->
        observations =
          quest["observations"]
          |> Enum.reject(&(fact_key(&1) == key))
          |> Kernel.++([observation])

        {:ok, bump(%{quest | "observations" => observations}, "accepted"), :accepted}
    end
  end

  defp fact_key(%{"kind" => "criterion.accepted"} = observation),
    do: {"criterion", first_evidence(observation)["criterion_id"]}

  defp fact_key(%{"kind" => "check.completed"} = observation) do
    evidence = first_evidence(observation)
    {"check", evidence["workflow"], evidence["job"]}
  end

  defp fact_key(%{"kind" => "review.accepted"}), do: {"review"}
  defp fact_key(%{"kind" => "merge.observed"}), do: {"merge"}

  defp fact_key(%{"kind" => kind}) when kind in @corrections,
    do: {"correction", kind}

  defp fact_key(_), do: {:unknown}

  defp project(quest) do
    outcome = quest["outcome"]

    # Corrections supersede everything recorded before them: a reopened
    # quest must re-earn every requirement, and a reverted quest is
    # withdrawn. Only observations after the last correction count.
    {since_correction, last_correction} =
      quest["observations"]
      |> Enum.sort_by(&{&1["occurred_at"], &1["occurrence_key"]})
      |> Enum.reduce({[], nil}, fn observation, {since, last} ->
        if observation["kind"] in @corrections,
          do: {[], observation["kind"]},
          else: {since ++ [observation], last}
      end)

    cond do
      last_correction == "outcome.reverted" ->
        Map.merge(quest, %{
          "status" => "withdrawn",
          "missing" => [],
          "verified_outcome_count" => 0
        })

      true ->
        latest = latest_by_fact(since_correction)
        missing = missing_requirements(outcome, latest)
        verified = missing == [] and quest["conflicts"] == []

        Map.merge(quest, %{
          "status" => if(verified, do: "verified", else: "unverified"),
          "missing" => missing,
          "verified_outcome_count" => if(verified, do: 1, else: 0)
        })
    end
  end

  defp latest_by_fact(observations) do
    Enum.reduce(observations, %{}, fn observation, acc ->
      Map.put(acc, fact_key(observation), observation)
    end)
  end

  defp missing_requirements(outcome, latest) do
    criteria_missing =
      for criterion <- outcome["required_criteria"],
          not Enum.any?(latest, fn {key, _} -> key == {"criterion", criterion} end),
          do: "criterion:#{criterion}"

    checks_missing =
      Enum.flat_map(outcome["required_checks"], fn check ->
        case latest[{"check", check["workflow"], check["job"]}] do
          nil ->
            ["check:#{check["workflow"]}:#{check["job"]}"]

          observation ->
            if first_evidence(observation)["conclusion"] == "success",
              do: [],
              else: ["check:#{check["workflow"]}:#{check["job"]}"]
        end
      end)

    review_missing =
      case latest[{"review"}] do
        nil ->
          ["review.accepted"]

        observation ->
          if first_evidence(observation)["decision"] in ["accepted", "approved"],
            do: [],
            else: ["review.accepted"]
      end

    merge_missing = if Map.has_key?(latest, {"merge"}), do: [], else: ["merge.observed"]
    criteria_missing ++ checks_missing ++ review_missing ++ merge_missing
  end

  defp validate_outcome(outcome) when is_map(outcome) do
    cond do
      not is_binary(outcome["id"]) or
          not Regex.match?(
            ~r/^linear:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i,
            outcome["id"]
          ) ->
        {:error, :invalid_outcome_id}

      not is_binary(outcome["criteria_revision"]) or outcome["criteria_revision"] == "" ->
        {:error, :invalid_criteria_revision}

      not is_list(outcome["required_criteria"]) or outcome["required_criteria"] == [] or
        length(outcome["required_criteria"]) != length(Enum.uniq(outcome["required_criteria"])) or
          not Enum.all?(outcome["required_criteria"], &(is_binary(&1) and &1 != "")) ->
        {:error, :invalid_required_criteria}

      not is_binary(outcome["policy_version"]) or outcome["policy_version"] == "" ->
        {:error, :invalid_policy_version}

      outcome["repository_id"] in [nil, ""] ->
        {:error, :invalid_repository_id}

      not is_integer(outcome["pr_number"]) or outcome["pr_number"] < 1 ->
        {:error, :invalid_pr_number}

      not is_binary(outcome["base_ref"]) or outcome["base_ref"] == "" ->
        {:error, :invalid_base_ref}

      not is_binary(outcome["candidate_sha"]) or not Regex.match?(@sha, outcome["candidate_sha"]) ->
        {:error, :invalid_candidate_sha}

      not is_list(outcome["required_checks"]) or outcome["required_checks"] == [] or
          not Enum.all?(outcome["required_checks"], &valid_required_check?/1) ->
        {:error, :invalid_required_checks}

      true ->
        :ok
    end
  end

  defp validate_outcome(_), do: {:error, :invalid_outcome}

  defp valid_required_check?(%{"workflow" => workflow, "job" => job})
       when is_binary(workflow) and is_binary(job),
       do: workflow != "" and job != ""

  defp valid_required_check?(_), do: false

  defp validate_observation(outcome, observation) do
    cond do
      observation["schema_version"] != 1 ->
        :invalid_schema

      observation["policy_version"] != outcome["policy_version"] ->
        :invalid_policy

      observation["outcome_id"] != outcome["id"] ->
        :invalid_outcome

      not is_binary(observation["candidate_sha"]) ->
        :invalid_candidate

      not Regex.match?(@sha, observation["candidate_sha"]) ->
        :invalid_candidate

      observation["candidate_sha"] != outcome["candidate_sha"] ->
        :stale_candidate

      not is_binary(observation["run_id"]) or observation["run_id"] == "" ->
        :invalid_run

      not is_binary(observation["attempt_id"]) or observation["attempt_id"] == "" ->
        :invalid_attempt

      not is_binary(observation["source"]) or observation["source"] == "" ->
        :invalid_source

      not is_binary(observation["occurrence_key"]) or observation["occurrence_key"] == "" ->
        :invalid_occurrence_key

      observation["kind"] not in @kinds ->
        :invalid_kind

      not is_binary(observation["occurred_at"]) or
          match?({:error, _}, DateTime.from_iso8601(observation["occurred_at"])) ->
        :invalid_timestamp

      not valid_verifier?(observation) ->
        :invalid_verifier

      not is_list(observation["evidence"]) or observation["evidence"] == [] or
          not is_map(List.first(observation["evidence"])) ->
        :invalid_evidence

      true ->
        validate_kind(outcome, observation)
    end
  end

  defp valid_verifier?(%{"verifier" => %{"kind" => kind, "id" => id}})
       when is_binary(kind) and is_binary(id),
       do: kind != "" and id != ""

  defp valid_verifier?(_), do: false

  defp validate_kind(outcome, %{"kind" => "criterion.accepted"} = observation) do
    evidence = first_evidence(observation)

    if observation["source"] == "factory_host" and
         observation["verifier"]["kind"] == "human_operator" and
         evidence["kind"] == "criterion_decision" and
         evidence["criterion_id"] in outcome["required_criteria"] and
         evidence["criteria_revision"] == outcome["criteria_revision"] do
      :ok
    else
      :invalid_criterion_evidence
    end
  end

  defp validate_kind(outcome, %{"kind" => "check.completed"} = observation) do
    evidence = first_evidence(observation)

    if observation["source"] == "github" and
         observation["verifier"]["kind"] == "authenticated_adapter" and
         evidence["kind"] == "check_run" and
         to_string(evidence["repository_id"]) == to_string(outcome["repository_id"]) and
         evidence["pr_number"] == outcome["pr_number"] and
         Enum.any?(
           outcome["required_checks"],
           &(&1["workflow"] == evidence["workflow"] and &1["job"] == evidence["job"])
         ) and
         evidence["conclusion"] in ["success", "failure", "cancelled"] do
      :ok
    else
      :invalid_check_evidence
    end
  end

  defp validate_kind(outcome, %{"kind" => "review.accepted"} = observation) do
    evidence = first_evidence(observation)

    verifier_ok =
      (observation["source"] == "factory_host" and
         observation["verifier"]["kind"] == "human_operator") or
        (observation["source"] == "github" and
           observation["verifier"]["kind"] == "authenticated_adapter")

    if verifier_ok and
         evidence["kind"] in ["candidate_review", "github_review", "pull_request_review"] and
         evidence["repository_id"] in [
           nil,
           to_string(outcome["repository_id"]),
           outcome["repository_id"]
         ] and
         evidence["pr_number"] in [nil, outcome["pr_number"]] and
         evidence["criteria_revision"] in [nil, outcome["criteria_revision"]] and
         evidence["decision"] in ["accepted", "approved", "changes_requested"] do
      :ok
    else
      :invalid_review_evidence
    end
  end

  defp validate_kind(outcome, %{"kind" => "merge.observed"} = observation) do
    evidence = first_evidence(observation)

    if observation["source"] == "github" and
         observation["verifier"]["kind"] == "authenticated_adapter" and
         evidence["kind"] == "pull_request_merge" and
         to_string(evidence["repository_id"]) == to_string(outcome["repository_id"]) and
         evidence["pr_number"] == outcome["pr_number"] and
         evidence["base_ref"] == outcome["base_ref"] and
         is_binary(evidence["merge_sha"]) and Regex.match?(@sha, evidence["merge_sha"]) do
      :ok
    else
      :invalid_merge_evidence
    end
  end

  defp validate_kind(outcome, %{"kind" => kind} = observation) when kind in @corrections do
    evidence = first_evidence(observation)
    decision = if kind == "outcome.reopened", do: "reopened", else: "reverted"

    if observation["source"] == "factory_host" and
         observation["verifier"]["kind"] == "human_operator" and
         evidence["kind"] == "outcome_correction" and evidence["decision"] == decision and
         evidence["criteria_revision"] == outcome["criteria_revision"] do
      :ok
    else
      :invalid_correction_evidence
    end
  end

  defp first_evidence(observation), do: List.first(observation["evidence"] || []) || %{}
end
