defmodule LiveforgeWeb.SessionLive do
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.ControlComponents
  import LiveforgeWeb.SessionComponents
  import LiveforgeWeb.ExplorerComponents
  import LiveforgeWeb.ReviewComponents
  alias Liveforge.{SessionBrowser, SessionControlStore, SessionControlState}

  def mount(_, _, socket) do
    if connected?(socket),
      do: Phoenix.PubSub.subscribe(Liveforge.PubSub, SessionControlStore.topic())

    {:ok,
     assign(socket,
       selected_event: nil,
       output_query: "",
       channel: "all",
       correlated_event: "",
       control_state: nil,
       control_feedback: ""
     )}
  end

  def handle_params(params, _, socket) do
    id = params["id"] || "sf-142"
    query = bounded(params["q"], 120)

    status =
      if params["status"] in ~w(running awaiting failed complete cancelled),
        do: params["status"],
        else: "all"

    session = Enum.find(SessionControlStore.sessions(), &(&1.id == id))
    events = SessionBrowser.events(id)
    selected_event = List.first(Enum.filter(events, &(&1.kind == "tool"))) || List.first(events)

    {:noreply,
     socket
     |> assign(
       control_state: SessionControlStore.snapshot(id),
       control_feedback: "",
       session: session,
       sessions: SessionBrowser.filter_sessions(query, status, SessionControlStore.sessions()),
       session_query: query,
       session_status: status,
       events: events,
       selected_event: selected_event,
       changed_files: Liveforge.Review.files(id),
       selected_file: List.first(Liveforge.Review.files(id)),
       trace_entries: Liveforge.Review.traces(id),
       output_query: "",
       channel: "all",
       correlated_event: ""
     )
     |> refresh_output()}
  end

  def handle_event("session_control", params, socket) do
    id = if socket.assigns.session, do: socket.assigns.session.id, else: nil

    case SessionControlStore.act(id, params) do
      {:ok, state} ->
        {:noreply, socket |> sync_control(state, "") |> acknowledge(params, state)}

      {:error, reason, state} ->
        {:noreply, sync_control(socket, state, SessionControlState.error_message(reason))}
    end
  end

  def handle_event("filter_sessions", params, socket) do
    q = bounded(params["q"], 120)

    status =
      if params["status"] in ~w(running awaiting failed complete cancelled),
        do: params["status"],
        else: "all"

    id = if socket.assigns.session, do: socket.assigns.session.id, else: "sf-142"

    {:noreply,
     push_patch(socket,
       to: "/sessions/#{id}?" <> URI.encode_query(%{"q" => q, "status" => status})
     )}
  end

  def handle_event("select_event", %{"event-id" => id}, socket) do
    case Enum.find(socket.assigns.events, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      event ->
        {:noreply,
         socket |> assign(selected_event: event, correlated_event: id) |> refresh_output()}
    end
  end

  def handle_event("select_file", %{"file-id" => id}, socket) do
    session_id = if socket.assigns.session, do: socket.assigns.session.id, else: ""

    case Liveforge.Review.file(session_id, id) do
      nil -> {:noreply, socket}
      file -> {:noreply, assign(socket, :selected_file, file)}
    end
  end

  def handle_event("clear_event", _, socket),
    do: {:noreply, socket |> assign(:correlated_event, "") |> refresh_output()}

  def handle_event("filter_output", params, socket) do
    channel = if params["channel"] in ~w(stdout stderr), do: params["channel"], else: "all"

    {:noreply,
     socket
     |> assign(output_query: bounded(params["query"], 200), channel: channel)
     |> refresh_output()}
  end

  def handle_info({:session_control, id, _event_snapshot}, socket) do
    current_id = if socket.assigns.session, do: socket.assigns.session.id, else: nil

    if id == current_id do
      # Fetch the authoritative latest snapshot; queued PubSub messages cannot roll state back.
      state = SessionControlStore.snapshot(id)
      changed = socket.assigns.control_state != state

      socket =
        sync_control(socket, state, if(changed, do: "", else: socket.assigns.control_feedback))

      {:noreply,
       if(changed, do: push_event(socket, "controls:invalidate", %{id: id}), else: socket)}
    else
      {:noreply,
       assign(
         socket,
         :sessions,
         SessionBrowser.filter_sessions(
           socket.assigns.session_query,
           socket.assigns.session_status,
           SessionControlStore.sessions()
         )
       )}
    end
  end

  defp sync_control(socket, state, feedback) do
    sessions = SessionControlStore.sessions()
    id = if socket.assigns.session, do: socket.assigns.session.id, else: nil

    assign(socket,
      control_state: state,
      control_feedback: feedback,
      session: Enum.find(sessions, &(&1.id == id)),
      sessions:
        SessionBrowser.filter_sessions(
          socket.assigns.session_query,
          socket.assigns.session_status,
          sessions
        )
    )
  end

  defp bounded(value, max) when is_binary(value), do: String.slice(value, 0, max)
  defp bounded(_, _), do: ""

  defp refresh_output(socket) do
    id = if socket.assigns.session, do: socket.assigns.session.id, else: ""

    lines =
      SessionBrowser.output(id)
      |> SessionBrowser.filter_output(
        socket.assigns.output_query,
        socket.assigns.channel,
        socket.assigns.correlated_event
      )

    assign(socket, :output_lines, lines)
  end

  def render(assigns) do
    ~H"""
    <div id="workspace" class="workspace liveforge-ui" phx-hook="Workspace" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <header class="topbar"><div class="row"><.link href="/" class="small muted">← Operations</.link><.link href="/gallery" class="small muted">Catalog</.link><.link href="/storybook" class="small muted">Storybook</.link><.link href="/factory" class="small muted">Factory</.link></div><div class="controls"><.theme_picker id="accent" label="Accent"/><button class="secondary compact" data-theme-toggle aria-label="Toggle light and dark theme">◐ Theme</button><span id="connection" class="connection small" role="status">● Live</span></div></header>
      <main id="main" class="explorer-page"><div class="page-heading"><div><span class="eyebrow">SESSION EXPLORER / DETERMINISTIC FIXTURES</span><h1>Inside the run<span class="heading-dot">.</span></h1><p class="muted">Open a session, select an execution event, and inspect its correlated output.</p></div></div>
        <form id="session-search" phx-change="filter_sessions" phx-submit="filter_sessions" class="explorer-filter"><label for="session-query" class="sr-only">Search sessions</label><input id="session-query" type="search" name="q" value={@session_query} placeholder="Search issue, branch, or worker…" phx-debounce="200" maxlength="120"/><label for="session-status" class="sr-only">Session status</label><select id="session-status" name="status"><option value="all" selected={@session_status == "all"}>All states</option><option :for={s <- ~w(running awaiting failed complete cancelled)} value={s} selected={@session_status == s}>{s}</option></select><button type="submit" class="secondary">Filter sessions</button></form>
        <div class="explorer-layout"><.session_list id="explorer-sessions" sessions={@sessions} selected_id={if @session, do: @session.id, else: nil}/>
          <div :if={!@session} class="card catalog-empty"><h2>Session not found</h2><p class="muted">Choose one of the sample sessions. No real agent connection is configured.</p></div>
          <div :if={@session} class="explorer-main"><a class="catalog-action" href={"/sessions/" <> @session.id <> "/observe"}>Open conversation and event workspace ↗</a><.session_header id="explorer-header" title={@session.title} issue={@session.issue} repository={@session.repository} branch={@session.branch} worker={@session.worker} status={@session.status} activity={@session.activity}/><.session_controls id="explorer-controls" state={@control_state} feedback={@control_feedback}/><p class="control-fixture-note muted small">Timeline, source artifacts, traces and process output below are historical attempt-1 fixtures. New control receipts appear above; simulated retries do not produce fresh tool output.</p><div class="session-panels"><.execution_timeline id="explorer-timeline" events={@events} selected_id={if @selected_event, do: @selected_event.id, else: nil} on_select="select_event"/><.event_inspector id="explorer-inspector" event={@selected_event}/></div>
            <div class="row"><button :if={@correlated_event != ""} class="secondary" phx-click="clear_event">Show all event output</button><a class="catalog-action" href={"/sessions/#{@session.id}/output?" <> URI.encode_query(%{"query" => @output_query, "channel" => @channel, "event_id" => @correlated_event})}>Download visible output · NDJSON</a></div>
            <.trace id="explorer-trace" entries={@trace_entries} on_select="select_event"/>
            <section class="review-workspace" aria-label="Session changes"><div class="section-title"><h2>Changes & source</h2><span class="muted small">Fixture artifacts · no workspace filesystem access</span></div><div class="review-panels"><.file_tree id="explorer-files" files={@changed_files} selected_id={if @selected_file, do: @selected_file.id, else: nil} on_select="select_file"/><div class="stack"><.diff_viewer id="explorer-diff" file={@selected_file}/><.code_block :if={@selected_file && !@selected_file.binary} id="explorer-source" code={if @selected_file.status == "deleted", do: @selected_file.before, else: @selected_file.after} filename={@selected_file.path} language={@selected_file.language} highlight_lines={[3]}/></div></div></section>
            <.output_controls id="explorer-output" lines={@output_lines} query={@output_query} channel={@channel} event_id={@correlated_event}/>
          </div>
        </div><footer class="main-footer muted small"><span>Fixtures only · no tools execute</span><span>Output follow is a viewing preference; it does not pause an agent.</span></footer>
      </main>
    </div>
    """
  end
end
