defmodule LiveforgeWeb.ControlComponents do
  @moduledoc "Petal-backed session interventions. The caller owns state, policy checks and execution."
  use Phoenix.Component
  import Phoenix.LiveView, only: [push_event: 3]
  import LiveforgeWeb.Components, only: [status: 1]
  alias Phoenix.LiveView.JS
  alias PetalComponents.{Button, AlertDialog}
  import LiveforgeUI.InputComponents, only: [textarea_field: 1]
  alias Liveforge.SessionControlState, as: State

  attr(:id, :string, required: true)
  attr(:state, :map, default: nil)
  attr(:feedback, :string, default: "")
  attr(:on_action, :string, default: "session_control")

  def session_controls(assigns) do
    ~H"""
    <section id={@id} class="card petal-scope session-controls" aria-label="Session controls" data-state={if @state, do: @state.status} data-connected={if @state, do: to_string(@state.connected)} data-writable={if @state, do: to_string(@state.writable)}>
      <div class="section-head"><h3>Session controls</h3><span class="eyebrow">SIMULATED HARNESS</span></div>
      <p :if={!@state} class="control-body muted">Choose a session to inspect its supported actions.</p>
      <div :if={@state} class="control-body">
        <div class="control-heading"><div><strong class="mono">{@state.session_id}</strong><span class="muted small">Attempt {@state.attempt} · revision {@state.revision}</span></div><.status status={@state.status}/></div>
        <p class="muted small">Actions update the demo session. They do not run an agent, execute a shell command, or call GitHub.</p>
        <p :if={!@state.connected} class="control-warning" role="status">Harness disconnected. Controls will become available when a transport is connected.</p>
        <p :if={!@state.writable} class="control-warning" role="status">Read-only observer. You can inspect this session but cannot change it.</p>
        <div class="actions">
          <Button.button variant="outline" disabled={!State.allowed?(@state, "retry")} phx-click={action(@state, @on_action, "retry")}>Retry run</Button.button>
          <Button.button variant="outline" color="danger" disabled={!State.allowed?(@state, "cancel")} phx-click={AlertDialog.open_alert_dialog("#{@id}-cancel")}>Cancel run</Button.button>
        </div>
        <p :if={@state.status == "complete"} class="muted small">This run is complete. Cancel and retry are unavailable.</p>
        <form id={"#{@id}-instruction-form"} class="control-instruction" phx-submit={@on_action} phx-hook="InstructionForm">
          <input type="hidden" name="session_id" value={@state.session_id}/><input type="hidden" name="revision" value={@state.revision}/><input type="hidden" name="action" value="instruction"/><input type="hidden" name="form_id" value={"#{@id}-instruction-form"}/>
          <.textarea_field label="Steer this attempt" id={"#{@id}-instruction"} name="instruction" value="" rows="2" maxlength="500" required disabled={!State.allowed?(@state, "instruction")} placeholder="Keep the change scoped to token expiry; preserve existing refresh behavior." aria-describedby={"#{@id}-instruction-hint"}/>
          <div class="control-instruction-footer"><span id={"#{@id}-instruction-hint"} class="muted small">Up to 500 characters · queued as operator context</span><Button.button type="submit" disabled={!State.allowed?(@state, "instruction")} phx-disable-with="Queueing…">Queue instruction</Button.button></div>
        </form>
        <div :if={@state.permission} class="control-permission" aria-label="Permission request">
          <div class="row"><span class="eyebrow amber">SCOPED PERMISSION</span><.status status={@state.permission.status}/></div>
          <h3>{@state.permission.title}</h3><p class="muted small">Request <code>{@state.permission.id}</code> · applies to this attempt only</p>
          <pre><code>{Jason.encode!(@state.permission.scope, pretty: true)}</code></pre>
          <div class="actions"><Button.button disabled={!State.allowed?(@state, "allow")} phx-click={action(@state, @on_action, "allow")}>Allow once</Button.button><Button.button variant="outline" disabled={!State.allowed?(@state, "deny")} phx-click={action(@state, @on_action, "deny")}>Deny request</Button.button></div>
        </div>
        <p :if={@feedback != ""} class="control-warning" role="alert">{@feedback}</p>
        <p class="foundation-notice" role="status">{@state.notice}</p>
        <details :if={@state.history != []} class="control-history" open><summary>Recent operator actions <span class="muted small">{length(@state.history)} retained</span></summary>
          <ol><li :for={entry <- Enum.reverse(@state.history)} id={"#{@id}-receipt-#{entry.id}"}><span class="mono muted small">#{entry.id} · attempt {entry.attempt} · {entry.action}</span><p>{entry.summary}</p></li></ol>
        </details>
        <AlertDialog.alert_dialog id={"#{@id}-cancel"} data-control-session={@state.session_id} title={"Cancel attempt #{@state.attempt}?"} description="Stop this simulated attempt. Its existing output stays available for inspection; retry creates a new attempt." confirm_label="Cancel attempt" cancel_label="Keep running" on_confirm={action(@state, @on_action, "cancel")} />
      </div>
    </section>
    """
  end

  defp action(state, event, action) do
    JS.push(event,
      value: %{
        action: action,
        session_id: state.session_id,
        revision: state.revision,
        request_id: if(state.permission, do: state.permission.id, else: nil)
      }
    )
  end

  @doc false
  def local_event(socket, params) do
    case State.transition(socket.assigns.control_state, params) do
      {:ok, state} ->
        {:noreply,
         socket
         |> assign(control_state: state, control_feedback: "")
         |> acknowledge(params, state)}

      {:error, reason} ->
        {:noreply, assign(socket, :control_feedback, State.error_message(reason))}
    end
  end

  @doc false
  def acknowledge(socket, params, state) do
    socket = push_event(socket, "controls:invalidate", %{id: state.session_id})

    if params["action"] == "instruction" and is_binary(params["form_id"]) and
         Regex.match?(~r/\A[A-Za-z0-9_-]{1,100}\z/, params["form_id"]),
       do: push_event(socket, "controls:instruction_ack", %{id: params["form_id"]}),
       else: socket
  end
end
