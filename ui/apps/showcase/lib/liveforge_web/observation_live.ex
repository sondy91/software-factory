defmodule LiveforgeWeb.ObservationLive do
  @moduledoc "Read-only session observation using a bounded adapter snapshot and local replay."
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.MessageActionComponents
  import LiveforgeWeb.PromptComponents
  import LiveforgeWeb.ObservationComponents
  import LiveforgeWeb.SessionComponents
  import LiveforgeWeb.ExplorerComponents
  import LiveforgeWeb.ReviewComponents
  import LiveforgeWeb.WorkspaceComponents
  alias Liveforge.{SessionFeed, SessionBrowser, Workspace, FollowupDraft}

  def mount(_, _, socket), do: {:ok, load(socket, "sf-142")}
  def handle_params(params, _, socket), do: {:noreply, load(socket, params["id"] || "sf-142")}
  def handle_event(event, params, socket), do: event(socket, event, params)
  def handle_info(message, socket), do: info(socket, message)

  def load(socket, id) do
    snapshot =
      case SessionFeed.snapshot(id) do
        {:ok, data} -> data
        _ -> nil
      end

    socket
    |> assign(
      observation: snapshot,
      observe_context: token(),
      observe_tick: token(),
      observe_cursor: if(snapshot, do: snapshot.cursor, else: 0),
      observe_playing: false,
      observe_selected: nil,
      observe_query: "",
      observe_channel: "all",
      observe_followup: FollowupDraft.initial(),
      observe_layout: Workspace.initial_state()
    )
    |> project()
  end

  def event(socket, event, params)
      when event in ~w(observe_action observe_select observe_filter observe_clear observe_message_action observe_followup_change observe_followup_submit observe_followup_reference observe_followup_decide) do
    if current?(socket, params), do: transition(socket, event, params), else: {:noreply, socket}
  end

  def event(socket, "observe_resize", params) do
    if current?(socket, params) and params["id"] == "observe-split-group",
      do:
        {:noreply,
         assign(
           socket,
           :observe_layout,
           Workspace.record_resize(socket.assigns.observe_layout, params)
         )},
      else: {:noreply, socket}
  end

  def event(socket, "observe_reset_layout", params) do
    if current?(socket, params) and params["id"] == "observe-split-group",
      do:
        {:noreply,
         push_event(socket, "workspace:reset", %{
           id: "observe-split-group",
           context_token: socket.assigns.observe_context
         })},
      else: {:noreply, socket}
  end

  def event(socket, _, _), do: {:noreply, socket}

  def info(socket, {:observe_tick, context, tick}) do
    if socket.assigns[:observation] && socket.assigns.observe_playing &&
         context == socket.assigns.observe_context && tick == socket.assigns.observe_tick do
      socket = advance(socket)
      schedule(socket)
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def info(socket, _), do: {:noreply, socket}

  defp transition(socket, "observe_action", %{"action" => action})
       when action in ~w(play pause step reset) do
    socket = assign(socket, :observe_tick, token())

    socket =
      case action do
        "play" ->
          assign(
            socket,
            :observe_playing,
            socket.assigns.observe_cursor < socket.assigns.observation.cursor
          )

        "pause" ->
          assign(socket, :observe_playing, false)

        "step" ->
          socket |> assign(:observe_playing, false) |> advance()

        "reset" ->
          socket
          |> assign(observe_playing: false, observe_cursor: 0, observe_selected: nil)
          |> project()
      end

    schedule(socket)
    {:noreply, socket}
  end

  defp transition(socket, "observe_message_action", params) do
    message =
      Enum.find(socket.assigns.observe_projection.messages, &(&1.id == params["event_id"]))

    state = socket.assigns.observe_followup

    if message && params["source_revision"] == Integer.to_string(state.source_revision) do
      case params["action"] do
        "inspect" ->
          transition(socket, "observe_select", %{"event-id" => message.id})

        "prepare" ->
          {:noreply,
           assign(
             socket,
             :observe_followup,
             FollowupDraft.prepare(state, message, params["source_revision"])
           )}

        _ ->
          {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  defp transition(socket, "observe_followup_decide", params) do
    visible? =
      Enum.any?(socket.assigns.observe_projection.messages, &(&1.id == params["event_id"]))

    if visible? or params["action"] == "keep",
      do:
        {:noreply,
         assign(
           socket,
           :observe_followup,
           FollowupDraft.decide(socket.assigns.observe_followup, params)
         )},
      else: {:noreply, socket}
  end

  defp transition(socket, event, params)
       when event in ~w(observe_followup_change observe_followup_submit observe_followup_reference) do
    action =
      case event do
        "observe_followup_change" -> "update"
        "observe_followup_submit" -> "submit"
        _ -> params["action"]
      end

    if action in ~w(update submit add remove),
      do:
        {:noreply,
         assign(
           socket,
           :observe_followup,
           FollowupDraft.form(socket.assigns.observe_followup, action, params)
         )},
      else: {:noreply, socket}
  end

  defp transition(socket, "observe_select", %{"event-id" => id}) do
    event = Enum.find(socket.assigns.observe_projection.timeline, &(&1.id == id))

    if event,
      do: {:noreply, socket |> assign(:observe_selected, id) |> project()},
      else: {:noreply, socket}
  end

  defp transition(socket, "observe_filter", params) do
    channel = if params["channel"] in ~w(stdout stderr), do: params["channel"], else: "all"

    {:noreply,
     socket
     |> assign(observe_channel: channel, observe_query: text(params["query"], 200))
     |> project()}
  end

  defp transition(socket, "observe_clear", _) do
    {:noreply, socket |> assign(:observe_selected, nil) |> project()}
  end

  defp transition(socket, _, _), do: {:noreply, socket}

  defp advance(socket) do
    cursor = min(socket.assigns.observe_cursor + 1, socket.assigns.observation.cursor)

    socket
    |> assign(
      observe_cursor: cursor,
      observe_playing:
        socket.assigns.observe_playing and cursor < socket.assigns.observation.cursor
    )
    |> project()
  end

  defp schedule(socket) do
    if connected?(socket) and socket.assigns.observe_playing,
      do:
        Process.send_after(
          self(),
          {:observe_tick, socket.assigns.observe_context, socket.assigns.observe_tick},
          650
        )
  end

  defp current?(socket, params),
    do:
      is_map(params) and not is_nil(socket.assigns[:observation]) and
        (params["context_token"] || params["context-token"]) == socket.assigns.observe_context

  defp token, do: Integer.to_string(System.unique_integer([:positive, :monotonic]))

  defp text(value, max) when is_binary(value) and byte_size(value) <= max do
    if String.valid?(value), do: :binary.copy(value), else: ""
  end

  defp text(_, _), do: ""

  defp project(socket) do
    visible =
      if socket.assigns.observation,
        do: SessionFeed.visible(socket.assigns.observation, socket.assigns.observe_cursor),
        else: []

    projection = SessionFeed.project(visible)
    selected = Enum.find(projection.timeline, &(&1.id == socket.assigns.observe_selected))

    output =
      SessionBrowser.filter_output(
        projection.output,
        socket.assigns.observe_query,
        socket.assigns.observe_channel,
        if(selected, do: selected.id, else: "")
      )

    traces =
      for e <- projection.timeline,
          e.kind == "tool",
          do: %{
            id: "trace-" <> e.id,
            title: e.title,
            description: e.summary,
            status: e.status,
            event_id: e.id,
            detail: Map.get(e, :output, ""),
            children: []
          }

    assign(socket,
      observe_projection: projection,
      observe_event: selected,
      observe_output: output,
      observe_traces: traces
    )
  end

  def message_fixture(socket, "long") do
    # Synthetic long gallery fixture; every action resolves this same server-owned text.
    text = Liveforge.MessageActions.fixture("long").message.text
    snapshot = socket.assigns.observation

    events =
      Enum.map(snapshot.events, fn event ->
        if event.id == "evt-004", do: %{event | text: text, summary: text}, else: event
      end)

    socket |> assign(:observation, %{snapshot | events: events}) |> project()
  end

  def message_fixture(socket, _), do: socket

  def conversation_fixture("empty", _), do: []

  def conversation_fixture("long", messages),
    do:
      Enum.map(messages, fn m ->
        if m.role == "agent",
          do: %{
            m
            | text:
                String.duplicate(
                  "The regression reproduces the expired-token fallback; review the linked tool event before continuing. ",
                  24
                )
          },
          else: m
      end)

  def conversation_fixture(_, messages), do: messages

  def render(assigns) do
    ~H"""
    <div id="workspace" class="workspace liveforge-ui" phx-hook="Workspace" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <header class="topbar"><nav class="row" aria-label="Primary"><a href="/factory">Factory</a><a href="/sessions">Sessions</a><a href="/gallery">Catalog</a><a href="/storybook">Storybook</a></nav><div class="controls"><.theme_picker id="accent" label="Accent"/><button class="secondary compact" data-theme-toggle aria-label="Toggle light and dark theme">◐ Theme</button><span id="connection" class="connection small" role="status">● Live</span></div></header>
      <main id="main" class="observation-page">{render_content(assigns)}</main>
    </div>
    """
  end

  def followup_panel(assigns) do
    ~H"""
        <section class="card observation-followup" aria-labelledby="observe-followup-title">
          <div class="section-head"><div><h2 id="observe-followup-title">Prepare a follow-up</h2><p class="muted small">Local draft preview · no instruction is sent to an agent.</p></div></div>
          <div class="observation-followup-body">
            <p :if={!@observe_followup.source} class="muted">Choose Prepare follow-up on a visible conversation message to start a source-bound draft.</p>
            <p :if={@observe_followup.source} class="mono muted small">Source {@observe_followup.source.id} · {@observe_followup.source.session_id} / {@observe_followup.source.run_id} / {@observe_followup.source.attempt_id}</p>
            <p :if={@observe_followup.notice} role="status" class="small">{@observe_followup.notice}</p>
            <div :if={@observe_followup.pending} class="followup-confirm" role="group" aria-label="Replace current draft">
              <p>Replace the current draft with a follow-up from {@observe_followup.pending.id}?</p>
              <button type="button" phx-click="observe_followup_decide" phx-value-action="replace" phx-value-event_id={@observe_followup.pending.id} phx-value-context_token={@observe_context} phx-value-source_revision={@observe_followup.source_revision}>Replace draft</button>
              <button type="button" class="secondary" phx-click="observe_followup_decide" phx-value-action="keep" phx-value-event_id={@observe_followup.pending.id} phx-value-context_token={@observe_context} phx-value-source_revision={@observe_followup.source_revision}>Keep current draft</button>
            </div>
            <.prompt_input :if={@observe_followup.source} id="observe-followup-composer" state={@observe_followup.prompt} context_token={@observe_context} source_revision={@observe_followup.source_revision} on_change="observe_followup_change" on_submit="observe_followup_submit" on_action="observe_followup_reference"/>
            <ol :if={@observe_followup.receipts != []} class="followup-receipts" aria-label="Local follow-up receipts"><li :for={receipt <- @observe_followup.receipts}><strong>Local preview · {receipt.source.id}</strong><span class="muted small">{receipt.source.run_id} / {receipt.source.attempt_id} · {receipt.model} · {length(receipt.attachments)} sample references{if receipt.web_search, do: " · web preview on", else: ""}</span><p>{receipt.text}</p></li></ol>
          </div>
        </section>
    """
  end

  def render_content(assigns) do
    ~H"""
    <div id="session-observation" class="session-observation petal-scope">
      <div class="page-heading"><div><span class="eyebrow">SESSION / EVENT WORKSPACE</span><h1>Follow the work<span class="heading-dot">.</span></h1><p class="muted">Conversation, activity and process output from one scoped event feed.</p></div><a :if={@observation} href={"/sessions/" <> @observation.session_id}>Open historical session controls ↗</a></div>
      <section :if={!@observation} class="card catalog-empty"><h2>Session not found</h2><p>Choose a known sample session. No harness connection is configured.</p><a href="/sessions">Browse sessions</a></section>
      <div :if={@observation} class="stack">
        <.session_header id="observe-header" title={@observation.session.title} issue={@observation.session.issue} repository={@observation.session.repository} branch={@observation.session.branch} worker={@observation.session.worker} status={@observation.session.status} activity={@observation.session.activity}/>
        <.observation_summary id="observe-summary" session_id={@observation.session_id} run_id={@observation.run_id} attempt_id={@observation.attempt_id} visible_count={@observe_cursor} total_count={@observation.cursor} cursor={@observe_cursor} playing={@observe_playing} context_token={@observe_context}/>
        <p class="muted small">Read-only fixture attempt. Reset then Play to reveal events incrementally; this does not start, pause or cancel an agent. Reload restores the complete fixture. Only public activity is shown.</p>
        <.resizable_workspace id="observe-split" context_token={@observe_context} on_resize="observe_resize" on_reset="observe_reset_layout" receipt={@observe_layout.receipt} title="Session workspace" subtitle="Read conversation alongside correlated execution output." primary_title="Conversation" primary_meta="Operator ↔ agent" secondary_title="Activity and output" secondary_meta="One event feed" separator_label="Resize conversation and execution panels">
          <:primary><.session_conversation id="observe-chat" messages={@observe_projection.messages} selected_id={@observe_selected} context_token={@observe_context}>
              <:actions :let={message}><.message_actions id={"observe-message-actions-" <> message.id} message={message} context_token={@observe_context} source_revision={@observe_followup.source_revision}/></:actions>
            </.session_conversation></:primary>
          <:secondary>
            <div class="observation-details">
              <div class="row"><span class="muted small">{if @observe_event, do: "Selected " <> @observe_event.id, else: "All visible event output"}</span><button :if={@observe_event} type="button" class="secondary compact" phx-click="observe_clear" phx-value-context-token={@observe_context}>Show all event output</button></div>
              <.event_inspector id="observe-inspector" event={@observe_event}/>
              <.output_controls id="observe-output" lines={@observe_output} query={@observe_query} channel={@observe_channel} event_id={@observe_selected || ""} context_token={@observe_context} on_filter="observe_filter"/>
            </div>
          </:secondary>
        </.resizable_workspace>
        {followup_panel(assigns)}
        <div class="observation-activity-grid"><.execution_timeline id="observe-timeline" events={@observe_projection.timeline} selected_id={@observe_selected} on_select="observe_select" context_token={@observe_context}/><.trace id="observe-trace" entries={@observe_traces} on_select="observe_select" context_token={@observe_context}/></div>
      </div>
    </div>
    """
  end
end
