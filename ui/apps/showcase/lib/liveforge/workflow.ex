defmodule Liveforge.Workflow do
  @moduledoc "Local demo correlation of tasks, attempts, checks and artifacts. No harness commands."
  alias Liveforge.{Artifacts, Delivery, Verification}
  # Explicit fictional snapshots, never inferred from an attempt's completion status.
  @check_samples %{
    {"sf-142", 2} => "running",
    {"sf-142", 1} => "failed",
    {"sf-145", 1} => "passed"
  }

  @keys ~w(workflow_composed workflow_queue workflow_history workflow_artifact workflow_checks workflow_all_attempts workflow_all_artifacts workflow_scope_label)a
  def keys, do: @keys

  def defaults do
    %{
      workflow_composed: true,
      workflow_queue: Delivery.attributes("task_queue", "default"),
      workflow_history: Delivery.attributes("run_history", "default"),
      workflow_artifact: Artifacts.attributes("artifact_browser", "default"),
      workflow_checks: Verification.fixture("verification_checks", "running"),
      workflow_all_attempts: Delivery.attributes("run_history", "default").attempts,
      workflow_all_artifacts: Artifacts.samples(),
      workflow_scope_label: "No task selected"
    }
    |> correlate()
  end

  def gallery(name, variant) do
    state = %{defaults() | workflow_composed: name == "factory_workspace"}

    case name do
      "task_queue" -> %{state | workflow_queue: Delivery.attributes(name, variant)}
      "run_history" -> %{state | workflow_history: Delivery.attributes(name, variant)}
      "artifact_browser" -> %{state | workflow_artifact: Artifacts.attributes(name, variant)}
      "verification_checks" -> %{state | workflow_checks: Verification.fixture(name, variant)}
      _ -> state
    end
  end

  def transition(state, "delivery_filter", params) when is_map(params) do
    queue =
      Map.merge(
        state.workflow_queue,
        Delivery.queue_event(state.workflow_queue, Map.put(params, "action", "filter"))
      )

    %{state | workflow_queue: queue}
  end

  def transition(state, "delivery_select", %{"id" => id}) do
    queue =
      Map.merge(
        state.workflow_queue,
        Delivery.queue_event(state.workflow_queue, %{"action" => "select", "id" => id})
      )

    maybe_correlate(%{state | workflow_queue: queue})
  end

  def transition(state, "history_select", %{"id" => id}) do
    history = state.workflow_history

    selected =
      Delivery.history_event(
        history.attempts,
        %{"action" => "select", "id" => id},
        history.selected_id
      )

    maybe_correlate(%{state | workflow_history: %{history | selected_id: selected}})
  end

  def transition(state, "artifact_select", %{"id" => id}) do
    artifact = state.workflow_artifact
    selected = Artifacts.select(artifact.artifacts, artifact.selected_id, id)
    %{state | workflow_artifact: %{artifact | selected_id: selected}}
  end

  def transition(state, _, _), do: state

  defp maybe_correlate(%{workflow_composed: true} = state), do: correlate(state)
  defp maybe_correlate(state), do: state

  defp correlate(state) do
    queue = state.workflow_queue
    task = Enum.find(Delivery.tasks(queue.tasks), &(&1.id == queue.selected_id))
    session = if task, do: task.session_id

    attempts =
      Delivery.attempts(state.workflow_all_attempts)
      |> Enum.filter(&(&1.session_id == session and session != nil))

    selected =
      Delivery.selected_id(attempts, state.workflow_history.selected_id) || first_id(attempts)

    attempt = Enum.find(attempts, &(&1.id == selected))
    number = if attempt, do: attempt.attempt

    artifacts =
      Artifacts.normalize(state.workflow_all_artifacts)
      |> Enum.filter(
        &(&1.session_id == session and &1.attempt == number and session != nil and number != nil)
      )

    check_variant = Map.get(@check_samples, {session, number}, "empty")

    %{
      state
      | workflow_history: %{state.workflow_history | attempts: attempts, selected_id: selected},
        workflow_artifact: %{
          state.workflow_artifact
          | artifacts: artifacts,
            selected_id: Artifacts.select(artifacts, state.workflow_artifact.selected_id, nil)
        },
        workflow_checks: Verification.fixture("verification_checks", check_variant),
        workflow_scope_label:
          if(task,
            do:
              "#{task.title} · #{session || "No session"} · #{if number, do: "attempt #{number}", else: "attempt unknown"}",
            else: "No task selected"
          )
    }
  end

  defp first_id([entry | _]), do: entry.id
  defp first_id(_), do: nil
end
