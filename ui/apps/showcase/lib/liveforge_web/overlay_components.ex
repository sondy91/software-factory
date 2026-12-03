defmodule LiveforgeWeb.OverlayComponents do
  @moduledoc "Context menu and named top-layer popover for a fixed sample session."
  use Phoenix.Component
  import LiveforgeUI.InteractiveComponents, only: [popover: 1]
  alias Liveforge.Overlays
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:on_event, :string, default: "overlay_event")

  def overlay_primitives(assigns) do
    state = Overlays.normalize(assigns.state)
    id = safe_id(assigns.id)

    assigns =
      assign(assigns,
        id: id,
        state: state,
        unavailable: state.readonly or state.disconnected or state.empty
      )

    ~H"""
    <section id={@id} class="card petal-scope overlay-demo" aria-labelledby={@id <> "-title"}>
      <header><h3 id={@id <> "-title"}>Session actions</h3><p>Open the actions button, or use the context menu on the session card.</p></header>
      <p :if={@state.receipt} role="status">{@state.receipt}</p>
      <p :if={@unavailable and !@state.empty} class="overlay-muted">Changes are unavailable while read-only or disconnected.</p>
      <p :if={@state.empty} class="overlay-muted">No session available.</p>
      <div :if={!@state.empty} class="overlay-demo__content">
        <LiveforgeUI.UtilityPrimitives.context_menu id={@id <> "-context"} disabled={@unavailable} class="overlay-context-trigger" menu_class="overlay-menu">
          <:trigger><div class="overlay-session"><strong>Session sf-142</strong><span>Right-click, long press, or press Shift+F10 for actions.</span></div></:trigger>
          <LiveforgeUI.UtilityPrimitives.menu_item label={if @state.pinned, do: "Unpin session", else: "Pin session"} phx-click={JS.push(@on_event, value: %{action: "pin", session_id: @state.session_id, context_token: @state.context_token, expected_revision: Integer.to_string(@state.revision)})} />
          <LiveforgeUI.UtilityPrimitives.menu_item href="/sessions/sf-142" label="Inspect session" />
          <LiveforgeUI.UtilityPrimitives.menu_item href="/gallery/artifact_browser" label="Open artifact gallery" />
          <LiveforgeUI.UtilityPrimitives.menu_separator />
          <LiveforgeUI.UtilityPrimitives.menu_item label="Cancel run unavailable" disabled />
        </LiveforgeUI.UtilityPrimitives.context_menu>
        <div class="overlay-actions">
          <.popover id={@id <> "-panel"} label="Session actions" labelledby={@id <> "-panel-title"} class="overlay-panel">
            <:trigger>Actions and preferences</:trigger>
            <h4 id={@id <> "-panel-title"}>Session actions</h4>
            <p>For session sf-142</p>
            <div class="overlay-panel__actions">
              <button type="button" disabled={@unavailable} phx-click={JS.push(@on_event, value: %{action: "pin", session_id: @state.session_id, context_token: @state.context_token, expected_revision: Integer.to_string(@state.revision)})}>{if @state.pinned, do: "Unpin session", else: "Pin session"}</button>
              <a href="/sessions/sf-142">Inspect session</a>
              <a href="/gallery/artifact_browser">Open artifact gallery</a>
              <button type="button" disabled>Cancel run unavailable</button>
            </div>
            <form phx-change={JS.push(@on_event, value: %{action: "preference"})}>
              <input type="hidden" name="session_id" value={@state.session_id} />
              <input :if={@state.context_token} type="hidden" name="context_token" value={@state.context_token} />
              <input type="hidden" name="expected_revision" value={@state.revision} />
              <input type="hidden" name="preference" value="off" />
              <label><input type="checkbox" name="preference" value="on" checked={@state.preference} disabled={@unavailable} /> Show session tips</label>
            </form>
            <button type="button" class="overlay-close" popovertarget={@id <> "-panel"} popovertargetaction="hide">Close</button>
          </.popover>
        </div>
      </div>
    </section>
    """
  end

  defp safe_id(id) when is_binary(id) and byte_size(id) in 1..64 do
    if String.valid?(id) and Regex.match?(~r/\A[a-zA-Z][a-zA-Z0-9_-]*\z/, id),
      do: :binary.copy(id),
      else: "overlay-demo"
  end

  defp safe_id(_), do: "overlay-demo"
end
