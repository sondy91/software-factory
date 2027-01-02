unless Code.ensure_loaded?(FactoryRunState),
  do: Code.require_file("factory_run_state.exs", __DIR__)

unless Code.ensure_loaded?(FactoryWorkerIdentity),
  do: Code.require_file("factory_worker_identity.exs", __DIR__)

defmodule FactoryLaunch do
  @moduledoc """
  Record a run attempt only from observed launch evidence.

  The Codex relay writes `launch-confirmation.json` when a `thread/start`
  result confirms the factory permission profile and the started model.
  This module validates that file, appends a durable runtime assignment
  for the run's deterministic logical worker, and records the attempt in
  `run-state.json`. Configured model intent is never used as evidence,
  and a missing or invalid confirmation raises instead of fabricating
  an attempt. Grok runs use a separate launcher and are not recorded here.
  """

  @confirmation_keys ~w(harness model provider permission_profile observed_at)

  def worker_id_for(issue_id) when is_binary(issue_id) do
    "worker-" <>
      (Base.encode16(:crypto.hash(:sha256, issue_id), case: :lower) |> String.slice(0, 16))
  end

  def workers_dir(run_root), do: Path.join([Path.dirname(Path.dirname(run_root)), "workers"])

  def confirmation!(run_root) do
    case File.read(Path.join(run_root, "launch-confirmation.json")) do
      {:ok, body} ->
        case JSON.decode(body) do
          {:ok, confirmation} ->
            unless valid?(confirmation),
              do: raise("Launch confirmation is invalid; preserve the run and reconcile")

            confirmation

          _ ->
            raise("Launch confirmation is not valid JSON; preserve the run and reconcile")
        end

      _ ->
        raise("Launch confirmation missing; worker launch was not observed, reconcile the run")
    end
  end

  defp valid?(%{} = confirmation) do
    Map.keys(confirmation) -- @confirmation_keys == [] and
      confirmation["harness"] == "codex" and
      is_binary(confirmation["model"]) and confirmation["model"] != "" and
      confirmation["provider"] in ["openai", "local"] and
      confirmation["permission_profile"] == "factory" and
      is_binary(confirmation["observed_at"]) and confirmation["observed_at"] != ""
  end

  defp valid?(_), do: false

  @doc """
  Record the attempt for `run_root` from its launch confirmation and finish
  it with `outcome` (`finished | blocked | failed | interrupted`). Idempotent
  when the same assignment is already recorded for this run.
  """
  def record!(run_root, outcome)
      when outcome in ["finished", "blocked", "failed", "interrupted"] do
    state =
      case FactoryRunState.load(run_root) do
        {:ok, state} -> state
        :error -> raise("run-state.json missing or invalid; preserve the run and reconcile")
      end

    confirmation = confirmation!(run_root)

    runtime = %{
      "harness" => "codex",
      "model" => confirmation["model"],
      "provider" => confirmation["provider"]
    }

    worker_id = worker_id_for(state["issue_id"])
    dir = workers_dir(run_root)

    case FactoryWorkerIdentity.load(dir, worker_id) do
      {:ok, _profile} ->
        :ok

      :error ->
        FactoryWorkerIdentity.create!(dir, "Factory worker", "worker", worker_id: worker_id)
    end

    # Deterministic from the observed evidence: replaying the same
    # confirmation reuses the assignment instead of minting a duplicate.
    digest =
      :crypto.hash(
        :sha256,
        Enum.join(
          [state["issue_id"], runtime["model"], runtime["provider"], confirmation["observed_at"]],
          "|"
        )
      )
      |> Base.encode16(case: :lower)
      |> String.slice(0, 16)

    assignment_id = "assignment-" <> digest

    {:ok, profile} =
      FactoryWorkerIdentity.record_assignment!(dir, worker_id, runtime,
        source: "dispatch",
        assignment_id: assignment_id
      )

    assignment =
      profile["assignments"]
      |> Enum.reverse()
      |> Enum.find(
        &(&1["source"] == "dispatch" and Map.take(&1, ~w(harness model provider)) == runtime)
      ) ||
        raise("Recorded assignment not found for launch confirmation")

    if Enum.any?(state["attempts"], fn attempt ->
         get_in(attempt, ["worker", "assignment", "assignment_id"]) == assignment["assignment_id"]
       end) do
      state
    else
      {:ok, attribution} = FactoryWorkerIdentity.attribution(profile, assignment["assignment_id"])
      attribution = Map.delete(attribution, "schema_version")

      {:ok, state} =
        FactoryRunState.record_attempt(state, %{
          "base_sha" => state["base_sha"],
          "worker" => attribution
        })

      {:ok, state} = FactoryRunState.finish_attempt(state, outcome)
      FactoryRunState.save!(run_root, state)
    end
  end
end

if System.get_env("FACTORY_LAUNCH_TEST") != "1" do
  # Controller-only library; no CLI entry point.
end
