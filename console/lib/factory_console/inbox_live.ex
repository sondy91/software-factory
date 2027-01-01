defmodule FactoryConsole.InboxLive do
  @moduledoc """
  Read-only needs-attention list over explicitly selected run roots.

  With no roots configured it shows the synthetic fixtures. Navigation and
  refresh only re-read local files; nothing is written. On desktop the
  selected run detail sits beside the list; narrow layouts replace the
  list with the detail (see the stylesheet).
  """

  use Phoenix.LiveView, layout: false

  alias FactoryConsole.{Components, Fixtures, Presentation, RunDetail, RunInbox, RunRoots}

  @filters [:needs_attention, :review_ready, :all]

  @impl true
  def mount(_params, _session, socket), do: {:ok, load(socket, :needs_attention)}

  @impl true
  def handle_params(params, _uri, socket) do
    filter =
      case params["filter"] do
        value when is_binary(value) ->
          Enum.find(@filters, &(Atom.to_string(&1) == value)) || socket.assigns.filter

        _ ->
          socket.assigns.filter
      end

    selected_id = params["selected"]

    {:noreply,
     socket
     |> assign(:filter, filter)
     |> assign(:selected_id, selected_id)
     |> refresh_rows()
     |> assign_selected()}
  end

  @impl true
  def handle_event("refresh", _params, socket),
    do: {:noreply, load(socket, socket.assigns.filter)}

  defp load(socket, filter) do
    roots = RunRoots.configured_roots()
    now = DateTime.utc_now()
    max_age = Application.get_env(:factory_console, :max_age_seconds, 3600)

    {runs, errors, source} =
      case roots do
        [] ->
          {Fixtures.snapshots(now), [], "synthetic fixtures (no run roots configured)"}

        _ ->
          {loaded_runs, loaded_errors} = RunRoots.load(roots)
          {loaded_runs, loaded_errors, "local run roots"}
      end

    socket
    |> assign(:roots, roots)
    |> assign(:source, source)
    |> assign(:errors, errors)
    |> assign(:runs, runs)
    |> assign(:now, now)
    |> assign(:max_age, max_age)
    |> assign(:filter, filter)
    |> assign(:selected_id, Map.get(socket.assigns, :selected_id))
    |> refresh_rows()
    |> assign_selected()
  end

  defp refresh_rows(socket) do
    assign(
      socket,
      :rows,
      RunInbox.rows(
        socket.assigns.runs,
        socket.assigns.now,
        socket.assigns.max_age,
        socket.assigns.filter
      )
    )
  end

  defp assign_selected(socket) do
    selected =
      case socket.assigns.selected_id do
        nil ->
          nil

        id ->
          Enum.find(socket.assigns.runs, &(&1.id == id))
          |> then(fn
            nil -> nil
            run -> RunDetail.project(run, socket.assigns.now, socket.assigns.max_age)
          end)
      end

    assign(socket, :selected, selected)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main class={"layout #{if @selected, do: "has-detail", else: ""}"}>
      <div class="list-pane">
        <div class="topbar">
          <h1>Factory runs</h1>
          <button phx-click="refresh" type="button">Refresh</button>
        </div>
        <p>Source: <%= @source %></p>
        <p :if={@roots != []}>Roots: <%= Enum.join(@roots, ", ") %></p>
        <p>Read-only. Refresh re-reads local sources only.</p>
        <nav class="filters" aria-label="Run filters">
          <.link :for={name <- [:needs_attention, :review_ready, :all]} patch={"/?filter=#{name}"} class={@filter == name && "current"} aria-current={@filter == name && "page"}><%= filter_label(name) %></.link>
        </nav>
        <Components.error_banner errors={@errors} />
        <div :if={@rows == []} class="empty" role="status" aria-label="Empty inbox">
          <h2><%= if @filter == :needs_attention, do: "Nothing needs attention", else: "No runs match this filter" %></h2>
          <p :if={@filter == :needs_attention}>No blocked, failed, uncertain, decision, or review-ready runs appear in this observation. This does not claim the factory is idle; running runs live under All runs.</p>
          <p :if={@filter != :needs_attention}>No runs match this filter in this observation.</p>
        </div>
        <ul :if={@rows != []} class="run-list" aria-label="Runs">
          <li :for={row <- @rows}>
            <.link patch={"/?filter=#{@filter}&selected=#{row.id}"} data-run-row={row.id} aria-current={@selected_id == row.id && "true"}>
              <span class="run-row-head">
                <span><%= row.issue %></span>
                <Components.status_badge status={row.status} />
              </span>
              <p class="run-reason"><%= Presentation.reason(row) %></p>
              <p class="run-age"><%= Presentation.observed_text(row.observed_at, @now) %></p>
            </.link>
          </li>
        </ul>
      </div>
      <div :if={@selected} class="detail-pane">
        <.link class="back" patch={"/?filter=#{@filter}"}>Back to inbox</.link>
        <Components.detail_panel detail={@selected} now={@now} source={@source} />
      </div>
      <p :if={@selected_id && @selected == nil} class="alert" role="alert">Selected run is not available in this observation.</p>
    </main>
    <link rel="stylesheet" href="/css/console.css" />
    <script src="/js/console.js" defer></script>
    """
  end

  defp filter_label(:needs_attention), do: "Needs attention"
  defp filter_label(:review_ready), do: "Review ready"
  defp filter_label(:all), do: "All runs"
end
