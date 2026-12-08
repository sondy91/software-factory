defmodule LiveforgeWeb.ResponseComponents do
  @moduledoc "Bounded streaming response with safe rich rendering and opt-in simulator controls."
  use Phoenix.Component
  import LiveforgeWeb.RichResponseComponents
  alias Phoenix.LiveView.JS
  alias PetalComponents.Button

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:on_action, :string, default: "response_action")
  attr(:interactive, :boolean, default: true)

  attr(:format, :string, default: "markdown", values: ["markdown", "plain"])

  def streaming_response(assigns) do
    ~H"""
    <section id={@id} class="card petal-scope response-card" aria-label="Streaming response" data-state={@state.status}>
      <div class="section-head"><div><span class="eyebrow">SIMULATED RESPONSE</span><h3>Streaming response</h3></div><span class="response-status" role="status">{String.capitalize(@state.status)}</span></div>
      <div class="response-meta muted small"><span>Run {@state.run_id}</span><span>Sequence {@state.cursor}</span><span>{@state.bytes} bytes</span></div>
      <div class="response-output" aria-label="Response text">
        <p :if={@state.text == ""} class="muted">No response text yet.</p>
        <%= if @state.text != "" do %>
          <%= if @format == "markdown" do %>
            <.rich_response id={@id <> "-rich"} text={@state.text} status={if(@state.status == "running", do: "streaming", else: if(@state.status == "failed", do: "failed", else: "complete"))}/>
            <details class="response-source-disclosure"><summary>Source text</summary><pre class="response-source">{"\n" <> @state.text}</pre></details>
          <% else %>
            <pre class="response-source">{"\n" <> @state.text}<span :if={@state.status == "running"} class="response-cursor" aria-hidden="true">▍</span></pre>
          <% end %>
        <% end %>
      </div>
      <p :if={@state.status == "failed"} class="response-message" role="status">The response failed. Partial text is retained.</p>
      <p :if={@state.status == "cancelled"} class="response-message" role="status">The response was cancelled. Partial text is retained.</p>
      <p class="muted small">Safe Markdown preview · simulated locally · no provider connected</p>
      <div :if={@interactive} class="actions response-actions" aria-label="Response simulator controls">
        <Button.button disabled={@state.status != "idle"} phx-click={action(@on_action, "start")}>Start</Button.button>
        <Button.button variant="outline" disabled={@state.status != "running"} phx-click={action(@on_action, "pause")}>Pause</Button.button>
        <Button.button variant="outline" disabled={@state.status != "paused"} phx-click={action(@on_action, "resume")}>Resume</Button.button>
        <Button.button variant="outline" phx-click={action(@on_action, "reset")}>Reset</Button.button>
      </div>
    </section>
    """
  end

  defp action(event, action), do: JS.push(event, value: %{action: action})
end
