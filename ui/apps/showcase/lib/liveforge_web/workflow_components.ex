defmodule LiveforgeWeb.WorkflowComponents do
  @moduledoc "Correlated local task workflow composition."
  use Phoenix.Component
  import LiveforgeWeb.DeliveryComponents
  import LiveforgeWeb.ArtifactComponents
  import LiveforgeWeb.VerificationComponents

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)

  def factory_workflow(assigns) do
    assigns = assign(assigns, Map.take(assigns.state, Liveforge.Workflow.keys()))

    ~H"""
    <section id={@id} class="factory-workflow" aria-label="Task delivery workflow">
      <div class="section-title"><div><span class="eyebrow">WORK → ATTEMPTS → OUTPUTS</span><h2>Delivery workflow</h2></div><span class="muted small">Correlated sample data</span></div>
      <.task_queue {Map.put(@workflow_queue, :id, @id <> "-queue")}/>
      <div class="workflow-scope" role="status"><span class="eyebrow">SELECTED TASK / ATTEMPT</span><strong>{@workflow_scope_label}</strong><p>Choose a task, then an attempt to inspect its reported checks and artifacts. This sample history is independent from the session explorer’s historical fixtures.</p></div>
      <div class="factory-delivery-grid"><.run_history {Map.put(@workflow_history, :id, @id <> "-history")}/><.verification_checks {Map.put(@workflow_checks, :id, @id <> "-checks")}/></div>
      <.artifact_browser {Map.merge(@workflow_artifact, %{id: @id <> "-artifacts", on_select: "artifact_select"})}/>
    </section>
    """
  end
end
