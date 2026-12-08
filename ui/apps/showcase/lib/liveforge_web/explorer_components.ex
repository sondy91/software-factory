defmodule LiveforgeWeb.ExplorerComponents do
  @moduledoc "Session navigation and read-only structured output. Fixtures use the same contracts as future harness adapters."
  use Phoenix.Component
  import LiveforgeUI.DisplayComponents, only: [empty_state: 1]
  import LiveforgeWeb.Components, only: [status: 1]

  @doc "A semantic session list with caller-owned selection. No custom listbox keyboard model."
  attr(:id, :string, required: true)
  attr(:sessions, :list, required: true)
  attr(:selected_id, :string, default: nil)
  attr(:on_select, :string, default: nil)

  def session_list(assigns) do
    ~H"""
    <section id={@id} class="card session-list" aria-label="Agent sessions"><div class="section-head"><h3>Agent sessions</h3><span class="muted small">{length(@sessions)} sessions</span></div>
      <.empty_state :if={@sessions == []} id={@id <> "-empty"} title="No sessions match these filters." description="Try another search or choose a different status."/>
      <ul><li :for={session <- @sessions} class={if @selected_id == session.id, do: "session-list-item selected", else: "session-list-item"}>
        <div class="row"><span class="mono muted small">{session.issue}</span><.status status={session.status}/></div>
        <button :if={@on_select} class="event-select" phx-click={@on_select} phx-value-session-id={session.id} aria-pressed={@selected_id == session.id}>{session.title}</button>
        <a :if={!@on_select} href={"/sessions/#{session.id}"} class="session-title">{session.title} ↗</a>
        <p class="muted small">{session.activity}</p><div class="session-list-meta mono muted small"><span>{session.worker}</span><span>{session.branch}</span></div>
      </li></ul>
    </section>
    """
  end

  @doc "Read-only stdout/stderr rows. Filtering and retention belong to the caller; following output is local browser state, not execution pause."
  attr(:id, :string, required: true)
  attr(:lines, :list, required: true)
  attr(:query, :string, default: "")
  attr(:channel, :string, default: "all")
  attr(:on_filter, :string, default: "filter_output")
  attr(:event_id, :string, default: "")

  attr(:context_token, :string, default: nil)

  def output_controls(assigns) do
    ~H"""
    <section id={@id} class="card structured-output" aria-label="Session process output">
      <div class="section-head"><h3>Process output</h3><span class="muted small">{length(@lines)} visible rows</span></div>
      <form phx-change={@on_filter} phx-submit={@on_filter} class="output-filters">
        <div><label for={"#{@id}-search"}>Search output</label><input id={"#{@id}-search"} type="search" name="query" value={@query} placeholder="Find text in stdout or stderr…" phx-debounce="200" maxlength="200"/></div>
        <div><label for={"#{@id}-channel"}>Output channel</label><select id={"#{@id}-channel"} name="channel"><option value="all" selected={@channel == "all"}>All channels</option><option value="stdout" selected={@channel == "stdout"}>stdout</option><option value="stderr" selected={@channel == "stderr"}>stderr</option></select></div>
        <input type="hidden" name="context_token" value={@context_token}/><input type="hidden" name="event_id" value={@event_id}/><button type="submit" class="secondary">Filter</button>
      </form>
      <div :if={@event_id != ""} class="output-correlation small muted">Correlated to {@event_id}. Clear event selection to inspect all output.</div>
      <div id={"#{@id}-scroll"} class="log-output structured-lines" phx-hook="LogTail" role="region" aria-label="Read-only stdout and stderr" tabindex="0">
        <p :if={@lines == []} class="muted">No output matches these filters.</p>
        <div :for={line <- @lines} id={"#{@id}-#{line.id}"} class="structured-line" data-channel={line.channel}><time class="muted">{line.time}</time><span class={if line.channel == "stderr", do: "amber", else: "green"}>{line.channel}</span><span>{line.text}</span></div>
      </div>
      <p class="terminal-footer muted small">Read-only fixture output · scrolling away stops auto-follow. No stdin or execution control.</p>
    </section>
    """
  end
end
