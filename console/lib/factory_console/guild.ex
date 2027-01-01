defmodule FactoryConsole.Guild do
  @moduledoc """
  Pure, read-only projection of verified factory work into guild quests.

  Observations follow ADR 0004 and ADR 0012. A worker report never verifies
  an outcome; only authenticated GitHub evidence and recorded human decisions
  through the factory host do. Projection is deterministic and side-effect
  free, so replaying the same accepted observations reconstructs the same
  quest state without touching Linear, GitHub, or the controller.
  """

  @supported_schema_version 1

  defstruct [:id, :display_name, :history]

  @type t :: %__MODULE__{id: String.t(), display_name: String.t(), history: [map()]}

  @doc "Create a persistent logical worker. Provider and session are history, not identity."
  def new(id, display_name) when is_binary(id) and is_binary(display_name) do
    %__MODULE__{id: id, display_name: display_name, history: []}
  end

  @doc "Record a provider or session switch, preserving identity and all history."
  def record_session(%__MODULE__{} = worker, provider, session_id, occurred_at) do
    entry = %{
      kind: "session",
      provider: provider,
      session_id: session_id,
      occurred_at: occurred_at
    }

    %{worker | history: worker.history ++ [entry]}
  end

  @doc "Fold session events into a worker in occurred order; identity never changes."
  def project_worker(id, display_name, session_events) do
    session_events
    |> Enum.sort_by(&{&1.occurred_at, &1.session_id})
    |> Enum.reduce(new(id, display_name), fn event, worker ->
      record_session(worker, event.provider, event.session_id, event.occurred_at)
    end)
  end

  @doc """
  Project one outcome from observations. Returns state, counts, missing
  requirements, provenance, and the worker identity carried by the outcome.
  """
  def project(outcome, observations) when is_map(outcome) and is_list(observations) do
    {accepted, duplicates, rejected, conflicts} = classify(outcome, observations)

    state = replay_state(outcome, accepted)

    %{
      outcome_id: outcome.id,
      issue: outcome.issue,
      worker_id: outcome.worker_id,
      state: state,
      verified_outcome_count: if(state == :verified, do: 1, else: 0),
      accepted: length(accepted),
      duplicates: duplicates,
      rejected: rejected,
      conflicts: conflicts,
      missing: missing(outcome, accepted, state),
      provenance: Enum.map(sort(accepted), &provenance/1)
    }
  end

  defp sort(observations), do: Enum.sort_by(observations, &{&1.occurred_at, &1.occurrence_key})

  # Canonical form for duplicate comparison: map key order must not
  # make the same fact look like a different one.
  defp normalized(%{} = map) do
    Map.new(Enum.sort_by(Map.to_list(map), &elem(&1, 0)), fn {k, v} -> {k, normalized(v)} end)
  end

  defp normalized(list) when is_list(list), do: Enum.map(list, &normalized/1)
  defp normalized(other), do: other

  defp classify(outcome, observations) do
    Enum.reduce(observations, {[], 0, 0, [], []}, fn observation,
                                                     {accepted, dups, rejected, conflicts, seen} ->
      key = {observation.source, observation.occurrence_key}

      cond do
        key in seen ->
          if Enum.any?(
               accepted,
               &(&1.key == key and normalized(&1.observation) == normalized(observation))
             ) do
            {accepted, dups + 1, rejected, conflicts, seen}
          else
            {accepted, dups, rejected + 1,
             conflicts ++ [%{key: key, reason: "conflicting facts for occurrence_key"}], seen}
          end

        trusted?(outcome, observation) ->
          {accepted ++ [%{key: key, observation: observation}], dups, rejected, conflicts,
           seen ++ [key]}

        true ->
          {accepted, dups, rejected + 1, conflicts, seen ++ [key]}
      end
    end)
    |> then(fn {accepted, dups, rejected, conflicts, _seen} ->
      {Enum.map(accepted, & &1.observation), dups, rejected, conflicts}
    end)
  end

  defp trusted?(outcome, observation) do
    observation.schema_version == @supported_schema_version and
      observation.policy_version == outcome.policy_version and
      observation.outcome_id == outcome.id and
      observation.candidate_sha == outcome.candidate_sha and
      kind_trusted?(outcome, observation)
  end

  defp kind_trusted?(outcome, observation) do
    case observation.kind do
      "criterion.accepted" ->
        human?(observation) and
          Enum.any?(observation.evidence, fn e ->
            e.kind == "criterion_decision" and e.criterion_id in outcome.required_criteria and
              e.criteria_revision == outcome.criteria_revision
          end)

      "review.accepted" ->
        human?(observation) and
          Enum.any?(observation.evidence, fn e ->
            e.kind == "candidate_review" and e.decision == "accepted" and
              e.repository_id == outcome.repository_id and e.pr_number == outcome.pr_number and
              e.criteria_revision == outcome.criteria_revision
          end)

      "check.completed" ->
        github?(observation) and
          Enum.any?(observation.evidence, fn e ->
            e.kind == "check_run" and e.conclusion == "success" and
              e.repository_id == outcome.repository_id and e.pr_number == outcome.pr_number and
              Enum.any?(outcome.required_checks, &(&1.workflow == e.workflow and &1.job == e.job))
          end)

      "merge.observed" ->
        github?(observation) and
          Enum.any?(observation.evidence, fn e ->
            e.kind == "pull_request_merge" and e.repository_id == outcome.repository_id and
              e.pr_number == outcome.pr_number and e.base_ref == outcome.base_ref and
              is_binary(e.merge_sha) and e.merge_sha =~ ~r/^[0-9a-f]{40}$/
          end)

      kind when kind in ["outcome.reopened", "outcome.reverted"] ->
        human?(observation)

      _ ->
        false
    end
  end

  defp human?(observation),
    do: observation.source == "factory_host" and observation.verifier.kind == "human_operator"

  defp github?(observation),
    do: observation.source == "github" and observation.verifier.kind == "authenticated_adapter"

  defp replay_state(outcome, accepted) do
    {verified, last_correction} =
      accepted
      |> sort()
      |> Enum.reduce({false, nil, []}, fn observation,
                                          {_verified, last_correction, since_correction} ->
        case observation.kind do
          kind when kind in ["outcome.reopened", "outcome.reverted"] ->
            {false, kind, []}

          _ ->
            current = since_correction ++ [observation]
            {complete?(outcome, current), last_correction, current}
        end
      end)
      |> then(fn {verified, last_correction, _} -> {verified, last_correction} end)

    cond do
      verified -> :verified
      last_correction == "outcome.reverted" -> :withdrawn
      true -> :unverified
    end
  end

  defp complete?(outcome, observations) do
    criteria =
      for o <- observations,
          o.kind == "criterion.accepted",
          e <- o.evidence,
          e.kind == "criterion_decision",
          do: e.criterion_id

    checks =
      for o <- observations,
          o.kind == "check.completed",
          e <- o.evidence,
          e.kind == "check_run",
          do: {e.workflow, e.job}

    required_checks = Enum.map(outcome.required_checks, &{&1.workflow, &1.job})

    Enum.all?(outcome.required_criteria, &(&1 in criteria)) and
      Enum.all?(required_checks, &(&1 in checks)) and
      Enum.any?(observations, &(&1.kind == "review.accepted")) and
      Enum.any?(observations, &(&1.kind == "merge.observed"))
  end

  defp missing(_outcome, _accepted, :verified), do: []

  defp missing(outcome, accepted, state) do
    if state == :withdrawn do
      []
    else
      kinds =
        [
          {"criterion.accepted",
           not Enum.all?(outcome.required_criteria, fn criterion ->
             Enum.any?(accepted, fn o ->
               o.kind == "criterion.accepted" and
                 Enum.any?(o.evidence, &(&1.criterion_id == criterion))
             end)
           end)},
          {"check.completed",
           not Enum.all?(outcome.required_checks, fn check ->
             Enum.any?(accepted, fn o ->
               o.kind == "check.completed" and
                 Enum.any?(o.evidence, &(&1.workflow == check.workflow and &1.job == check.job))
             end)
           end)},
          {"review.accepted", not Enum.any?(accepted, &(&1.kind == "review.accepted"))},
          {"merge.observed", not Enum.any?(accepted, &(&1.kind == "merge.observed"))}
        ]

      for {kind, absent} <- kinds, absent, do: kind
    end
  end

  defp provenance(observation) do
    %{
      kind: observation.kind,
      source: observation.source,
      occurrence_key: observation.occurrence_key,
      verifier: observation.verifier.id,
      occurred_at: observation.occurred_at,
      evidence: Enum.map(observation.evidence, &{&1.kind, to_string(Map.get(&1, :id))})
    }
  end
end
