defmodule Liveforge.Stories.SessionWorkspace do
  use PhoenixStorybook.Story, :example
  import LiveforgeWeb.SessionComponents
  import LiveforgeWeb.ControlComponents

  def doc,
    do:
      "Select an emitted activity event to inspect its correlated payload. Deterministic fixtures; no agent connection."

  @impl true
  def mount(_, _, socket),
    do:
      {:ok,
       assign(socket,
         selected_event: Liveforge.SessionFixtures.event("evt-003"),
         control_state: Liveforge.SessionControlState.fixture("running"),
         control_feedback: ""
       )}

  @impl true
  def handle_event("select_event", %{"event-id" => id}, socket) do
    case Liveforge.SessionFixtures.event(id) do
      nil -> {:noreply, socket}
      event -> {:noreply, assign(socket, :selected_event, event)}
    end
  end

  def handle_event("session_control", params, socket), do: local_event(socket, params)

  @impl true
  def render(assigns) do
    ~H"""
    <div class="session-preview">
      <.session_header id="storybook-session" title="Fix token refresh expiry handling" issue="SF-142" repository="software-factory" branch="feat/token-refresh" worker="Wraith-01" status={@control_state.status} activity={@control_state.notice}/><.session_controls id="storybook-workspace-controls" state={@control_state} feedback={@control_feedback}/>
      <div class="session-panels"><.execution_timeline id="storybook-timeline" events={Liveforge.SessionFixtures.events()} selected_id={@selected_event.id} on_select="select_event"/><.event_inspector id="storybook-inspector" event={@selected_event}/></div>
    </div>
    """
  end
end
