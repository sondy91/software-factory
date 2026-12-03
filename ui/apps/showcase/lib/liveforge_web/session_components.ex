defmodule LiveforgeWeb.SessionComponents do
  @moduledoc "Session inspection components. Event data is supplied by the caller and rendered as escaped text."
  use Phoenix.Component
  import LiveforgeWeb.Components, only: [status: 1]

  @doc "A session identity and current activity summary. Actions are supplied by the owning LiveView."
  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:issue, :string, required: true)
  attr(:repository, :string, required: true)
  attr(:branch, :string, required: true)
  attr(:worker, :string, required: true)
  attr(:status, :string, default: "running")
  attr(:activity, :string, required: true)
  slot(:actions)

  def session_header(assigns) do
    ~H"""
    <section id={@id} class="card session-header" aria-label="Session summary">
      <div class="row"><span class="eyebrow">SESSION / {@issue}</span><.status status={@status}/></div>
      <h2>{@title}</h2><p class="muted mono small">{@repository} <span aria-hidden="true">/</span> {@branch}</p>
      <div class="session-identity"><span class="avatar">◇</span><div><strong>{@worker}</strong><p class="muted small">{@activity}</p></div></div>
      <div :if={@actions != []} class="actions">{render_slot(@actions)}</div>
    </section>
    """
  end

  @doc "Chronological emitted activity. Optional on_select event carries event-id; no hidden model reasoning is inferred."
  attr(:id, :string, required: true)
  attr(:events, :list, required: true)
  attr(:selected_id, :string, default: nil)
  attr(:on_select, :string, default: nil)

  attr(:context_token, :string, default: nil)

  def execution_timeline(assigns) do
    ~H"""
    <section id={@id} class="card execution-timeline" aria-label="Execution timeline">
      <div class="section-head"><h3>Execution timeline</h3><span class="muted small">{length(@events)} events</span></div>
      <p :if={@events == []} class="timeline-empty muted">No events yet. Activity will appear when the session starts.</p>
      <ol class="event-list"><li :for={event <- @events} class={if @selected_id == event.id, do: "event selected", else: "event"}>
        <span class="event-marker" aria-hidden="true">{icon(event.kind)}</span>
        <div class="event-content"><div class="row"><span class="eyebrow">{event.kind}</span><time class="mono muted small">{event.time}</time></div>
          <button :if={@on_select} class="event-select" phx-click={@on_select} phx-value-event-id={event.id} phx-value-context-token={@context_token} aria-pressed={@selected_id == event.id}>{event.title}</button>
          <h3 :if={!@on_select}>{event.title}</h3>
          <p class="muted small">{event.summary}</p><.status status={event.status}/>
        </div>
      </li></ol>
    </section>
    """
  end

  @doc "Inspect a correlated activity payload, including command arguments, output, stderr and exit status where emitted."
  attr(:id, :string, required: true)
  attr(:event, :map, default: nil)

  def event_inspector(assigns) do
    ~H"""
    <section id={@id} class="card event-inspector" aria-label="Event inspector"><div class="section-head"><h3>Event inspector</h3><span class="mono small muted">{if @event, do: @event.id, else: "No selection"}</span></div>
      <div :if={!@event} class="inspector-body"><p class="muted">Select a timeline event to inspect its details.</p></div>
      <div :if={@event} class="inspector-body"><div class="row"><span class="eyebrow">{@event.kind}</span><.status status={@event.status}/></div><h3>{@event.title}</h3><p class="muted">{@event.summary}</p>
        <dl class="event-facts"><div><dt>Time</dt><dd>{@event.time}</dd></div><div><dt>Duration</dt><dd>{Map.get(@event, :duration, "—")}</dd></div><div><dt>Exit code</dt><dd>{Map.get(@event, :exit_code, "—")}</dd></div></dl>
        <div :if={Map.has_key?(@event, :input)}><span class="eyebrow">INPUT / ARGUMENTS</span><pre><code>{format_payload(@event.input)}</code></pre></div>
        <div :if={Map.has_key?(@event, :output)}><span class="eyebrow">OUTPUT</span><pre><code>{format_payload(@event.output)}</code></pre></div>
        <div :if={Map.has_key?(@event, :stderr)}><span class="eyebrow amber">STDERR</span><pre><code>{@event.stderr}</code></pre></div>
      </div>
    </section>
    """
  end

  defp format_payload(value) when is_binary(value), do: value
  defp format_payload(value), do: Jason.encode!(value, pretty: true)
  defp icon("tool"), do: "⌘"
  defp icon("approval"), do: "◇"
  defp icon("error"), do: "!"
  defp icon(_), do: "·"
end
