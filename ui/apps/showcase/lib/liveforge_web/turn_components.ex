defmodule LiveforgeWeb.TurnComponents do
  @moduledoc "Conversation checkpoint and suggestion controls."
  use Phoenix.Component
  alias Liveforge.Turns
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:on_event, :string, default: "turn_checkpoint")

  def checkpoint(assigns) do
    state = Turns.normalize(assigns.state)
    assigns = assign(assigns, state: state, unavailable: state.readonly or state.disconnected)

    ~H"""
    <section id={@id} class="card petal-scope turns-card" aria-label="Conversation checkpoints">
      <header><h3>Checkpoints</h3><p>Return to an earlier point in this conversation.</p></header>
      <p :if={@state.receipt} role="status">{@state.receipt}</p>
      <p :if={@unavailable} class="turns-muted">Restore is unavailable while read-only or disconnected.</p>
      <p :if={@state.checkpoints == []} class="turns-muted">No checkpoints yet.</p>
      <ol class="turns-list"><li :for={checkpoint <- @state.checkpoints}>
        <% {retained, later} = Turns.checkpoint_counts(@state, checkpoint) %>
        <div class="turns-row"><div><strong>{checkpoint.label}</strong><p>{retained} retained · {later} later {if later == 1, do: "turn", else: "turns"}</p></div>
          <PetalComponents.Button.button type="button" color="gray" variant="outline" size="sm" disabled={@unavailable} aria-label={"Review restore to #{checkpoint.label}"} phx-click={JS.push(@on_event, value: %{action: "review", id: checkpoint.id, expected_revision: @state.revision})}>Review restore</PetalComponents.Button.button>
        </div>
        <div :if={@state.pending && @state.pending.id == checkpoint.id} class="turns-review" aria-label={"Review restore to #{checkpoint.label}"}>
          <strong>Restore to {checkpoint.label}?</strong><p>This keeps {retained} turns and removes {later} later {if later == 1, do: "turn", else: "turns"} from this demo conversation.</p>
          <div class="turns-actions"><PetalComponents.Button.button type="button" color="gray" variant="outline" size="sm" disabled={@unavailable} phx-click={JS.push(@on_event, value: %{action: "cancel"})}>Cancel</PetalComponents.Button.button>
          <PetalComponents.Button.button type="button" color="primary" size="sm" disabled={@unavailable} phx-click={JS.push(@on_event, value: %{action: "confirm", id: checkpoint.id, expected_revision: @state.pending.revision})}>Confirm restore</PetalComponents.Button.button></div>
        </div>
      </li></ol>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:on_event, :string, default: "turn_suggestion")

  def suggestions(assigns) do
    state = Turns.normalize(assigns.state)
    assigns = assign(assigns, state: state, unavailable: state.readonly or state.disconnected)

    ~H"""
    <section id={@id} class="card petal-scope turns-card" aria-label="Suggested prompts">
      <header><h3>Suggestions</h3><p>Choose a prompt to add to the composer.</p></header>
      <p :if={@state.suggestions == []} class="turns-muted">No suggestions available.</p>
      <div class="turns-chips"><PetalComponents.Button.button :for={suggestion <- @state.suggestions} type="button" color="gray" variant="outline" size="sm" disabled={@unavailable or suggestion.disabled} aria-pressed={to_string(@state.selected_suggestion == suggestion.text)} phx-click={JS.push(@on_event, value: %{action: "select", id: suggestion.id})}>{suggestion.text}</PetalComponents.Button.button></div>
    </section>
    """
  end
end
