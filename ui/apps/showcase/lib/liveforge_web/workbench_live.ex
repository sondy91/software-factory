defmodule LiveforgeWeb.WorkbenchLive do
  @moduledoc "Composed AI patterns; isolated local data with no harness connection."
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.OverlayComponents
  import LiveforgeWeb.WorkspaceComponents
  import LiveforgeWeb.ClarificationComponents
  import LiveforgeWeb.ResponseComponents
  import LiveforgeWeb.DiagnosticComponents
  import LiveforgeWeb.EvidenceComponents
  import LiveforgeWeb.TurnComponents
  import LiveforgeWeb.PromptComponents
  alias Liveforge.{Evidence, Turns, Workbench}
  alias PetalComponents.Button

  def mount(_, _, socket) do
    token = context_token()

    {:ok,
     socket
     |> assign(Workbench.defaults())
     |> assign(:workspace_group_id, "workbench-split-group")
     |> assign(:workspace_context_token, token)
     |> assign(
       :workbench_overlays,
       Map.put(
         Liveforge.Overlays.attributes("overlay_primitives", "default").state,
         :context_token,
         token
       )
     )
     |> LiveforgeWeb.ResponseIntegration.mount(true)}
  end

  def context_token, do: Integer.to_string(System.unique_integer([:positive, :monotonic]))

  def handle_event(event, params, socket), do: demo_event(socket, event, params)

  def handle_info({:response_updated, _, _}, socket),
    do: {:noreply, LiveforgeWeb.ResponseIntegration.refresh(socket)}

  def handle_info(_, socket), do: {:noreply, socket}

  def demo_event(socket, "response_action", params),
    do: LiveforgeWeb.ResponseIntegration.action(socket, params)

  def demo_event(socket, "workspace_reset", params) do
    if workspace_context?(socket, params) do
      {:noreply,
       push_event(socket, "workspace:reset", %{
         id: socket.assigns.workspace_group_id,
         context_token: socket.assigns.workspace_context_token
       })}
    else
      {:noreply, socket}
    end
  end

  def demo_event(socket, "workspace_resize", params) do
    if workspace_context?(socket, params) do
      {:noreply,
       assign(
         socket,
         :workspace_state,
         Liveforge.Workspace.record_resize(socket.assigns.workspace_state, params)
       )}
    else
      {:noreply, socket}
    end
  end

  def demo_event(socket, event, params) do
    next = Workbench.transition(socket.assigns, event, params)
    {:noreply, assign(socket, Map.take(next, Workbench.keys()))}
  end

  defp workspace_context?(socket, params) do
    is_map(params) and
      socket.assigns[:workspace_group_id] in ["workbench-split-group", "specimen-split-group"] and
      params["id"] == socket.assigns.workspace_group_id and
      params["context_token"] == socket.assigns[:workspace_context_token]
  end

  def render(assigns) do
    ~H"""
    <div id="workspace" phx-hook="Workspace" class="workspace liveforge-ui" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <header class="topbar"><nav class="row" aria-label="Primary"><a href="/factory" class="small muted">Factory</a><a href="/sessions" class="small muted">Sessions</a><a href="/gallery" class="small muted">Catalog</a><a href="/storybook" class="small muted">Storybook</a></nav><div class="controls"><.theme_picker id="accent" label="Accent"/><button class="secondary compact" data-theme-toggle aria-label="Toggle light and dark theme">◐ Theme</button><span id="connection" class="connection small" role="status">● Live</span></div></header>
      <main id="main" class="workbench-page">{render_content(assigns)}</main>
    </div>
    """
  end

  def render_content(assigns) do
    assigns =
      assign(assigns,
        sources: Evidence.normalize(assigns.workbench_sources.data),
        turns: Turns.normalize(assigns.workbench_turns)
      )

    ~H"""
    <div id="ai-workbench" class="ai-workbench petal-scope">
      <div class="page-heading"><div><span class="eyebrow">SOFTWARE FACTORY / AI PATTERNS</span><h1>Review, understand, continue<span class="heading-dot">.</span></h1><p class="muted">Inspect diagnostics, follow evidence, and prepare the next instruction.</p></div><a href="/factory" class="small muted">Back to factory ↗</a></div>
      <p class="factory-sample-note">Independent sample diagnostics and conversation. Restoring affects only the demo turns below. Response controls share one node-local demo stream. Prompts are recorded locally; no agent, web search, upload or repository action runs.</p>
      <.overlay_primitives id="workbench-overlays" state={@workbench_overlays}/>
      <.resizable_workspace id="workbench-split" context_token={@workspace_context_token} receipt={@workspace_state.receipt}/>
      <div class="workbench-review-grid"><div class="stack"><.test_results {Map.merge(@workbench_tests, %{id: "workbench-tests", filter_event: "diagnostic_filter"})}/><.stack_trace {Map.merge(@workbench_stack, %{id: "workbench-stack", select_event: "diagnostic_frame"})}/></div><div class="stack"><section class="card workbench-explanation" aria-label="Evidence context"><span class="eyebrow">REVIEW NOTES</span><h2>Follow the evidence</h2><p>Use the source details to inspect the caller’s supporting material.</p><.inline_citation {Map.put(@workbench_citation, :id, "workbench-citation")}/><div class="workbench-source-select" aria-label="Select citation"><Button.button :for={source <- @sources.sources} size="sm" variant="outline" phx-click="evidence_select" phx-value-id={source.id} aria-pressed={to_string(source.id == @workbench_citation.data.selected_id)}>{source.title}</Button.button></div></section><.sources {Map.put(@workbench_sources, :id, "workbench-sources")}/><section class="card workbench-conversation" aria-label="Demo conversation"><span class="eyebrow">DEMO TURNS</span><h2>Conversation checkpoints</h2><ol><li :for={turn <- @turns.turns}><span>{turn.id}</span><p>{turn.text}</p></li></ol><p class="muted small">Revision {@turns.revision} · {length(@turns.turns)} retained turns</p></section><.checkpoint id="workbench-checkpoint" state={@workbench_turns}/></div></div>
      <div class="workbench-next-grid"><.questionnaire id="workbench-questionnaire" state={@workbench_clarifications}/><.streaming_response id="workbench-response" {@workbench_response}/></div>
      <section class="workbench-compose" aria-label="Prepare next instruction"><.suggestions id="workbench-suggestions" state={@workbench_turns}/><.prompt_input id="workbench-prompt" state={@workbench_prompt}/></section>
    </div>
    """
  end
end
