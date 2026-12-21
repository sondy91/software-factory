defmodule FactoryConsole.InboxLive do
  @moduledoc """
  Read-only needs-attention list over explicitly selected run roots.

  With no roots configured it shows the synthetic fixtures. Navigation and
  refresh only re-read local files; nothing is written.
  """

  use Phoenix.LiveView, layout: false

  alias FactoryConsole.{Fixtures, RunInbox, RunRoots}

  @filters [:needs_attention, :review_ready, :all]

  @impl true
  def mount(_params, _session, socket) do
    {:ok, load(socket, :needs_attention)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    filter =
      case params["filter"] do
        value when is_binary(value) ->
          case Enum.find(@filters, &(Atom.to_string(&1) == value)) do
            nil -> socket.assigns.filter
            found -> found
          end

        _ ->
          socket.assigns.filter
      end

    {:noreply, assign(socket, :filter, filter) |> refresh_rows()}
  end

  @impl true
  def handle_event("refresh", _params, socket) do
    {:noreply, load(socket, socket.assigns.filter)}
  end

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
    |> refresh_rows()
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

  @impl true
  def render(assigns) do
    ~H"""
    <main>
      <h1>Factory runs</h1>
      <p>Source: <%= @source %></p>
      <p :if={@roots != []}>Roots: <%= Enum.join(@roots, ", ") %></p>
      <nav>
        <.link patch="/?filter=needs_attention" class={@filter == :needs_attention && "current"}>Needs attention</.link>
        <.link patch="/?filter=review_ready" class={@filter == :review_ready && "current"}>Review ready</.link>
        <.link patch="/?filter=all" class={@filter == :all && "current"}>All runs</.link>
      </nav>
      <button phx-click="refresh" type="button">Refresh</button>
      <section :if={@errors != []} aria-label="Unreadable records">
        <h2>Unreadable records</h2>
        <ul>
          <li :for={error <- @errors}><%= error.path %>: <%= error.reason %></li>
        </ul>
      </section>
      <p :if={@rows == []}>No runs match this filter.</p>
      <ul>
        <li :for={row <- @rows}>
          <a href={"/runs/#{row.id}"}><%= row.issue %></a>
          <span><%= row.status %></span>
          <span>observed <%= format_time(row.observed_at) %></span>
          <span :if={row.summary}>— <%= row.summary %></span>
        </li>
      </ul>
    </main>
    """
  end

  defp format_time(nil), do: "unknown"
  defp format_time(%DateTime{} = time), do: DateTime.to_iso8601(time)
end
