defmodule LiveforgeWeb.MonitoringComponents do
  @moduledoc "Reusable fictional notification inbox and accessible monitoring overview."
  use Phoenix.Component
  alias Liveforge.Monitoring
  alias Phoenix.LiveView.JS

  @doc "Mount once per LiveView; PetalToast must be registered in the LiveSocket hooks."
  attr(:id, :string, default: "factory-toast-group")

  def toast_group(assigns) do
    ~H"""
    <LiveforgeUI.UtilityPrimitives.toast_region id={@id} position="bottom-right" duration={5000}/>
    """
  end

  @doc "Push a known inbox entry as a toast; action always returns through notification_action."
  def notify(socket, entry) do
    case Monitoring.normalize_entries([entry]) do
      [entry] ->
        LiveforgeUI.UtilityPrimitives.notify(socket, entry.kind,
          id: entry.id,
          title: entry.title,
          description: entry.detail,
          duration: if(entry.kind in [:danger, :error], do: :infinity, else: 5000),
          action: %{
            label: "View details",
            event: "notification_action",
            value: %{action: "open", id: entry.id}
          }
        )

      [] ->
        socket
    end
  end

  attr(:id, :string, required: true)
  attr(:entries, :list, default: [])
  attr(:filter, :string, default: "all")
  attr(:on_action, :string, default: "notification_action")

  def notifications(assigns) do
    entries = Monitoring.normalize_entries(assigns.entries)

    assigns =
      assigns
      |> assign(:entries, entries)
      |> assign(:visible, Monitoring.visible(entries, assigns.filter))

    ~H"""
    <section id={@id} class="monitor-panel notification-panel" aria-label="Notifications">
      <header class="monitor-heading"><div><p class="monitor-kicker">OPERATOR INBOX</p><h3>Notifications</h3><p class="monitor-subtitle">Updates from your factory · sample data</p></div><span class="monitor-badge">{Monitoring.unread(@entries)} unread</span></header>
      <div class="monitor-toolbar"><div class="monitor-filters" aria-label="Filter notifications"><button :for={{label, value} <- [{"All", "all"}, {"Unread", "unread"}, {"Failed", "failed"}]} type="button" aria-pressed={to_string(@filter == value)} phx-click={JS.push(@on_action, value: %{action: "filter", filter: value})}>{label}</button></div><button type="button" class="monitor-link" phx-click={JS.push(@on_action, value: %{action: "mark_all"})} disabled={Monitoring.unread(@entries) == 0}>Mark all read</button></div>
      <p :if={@entries == []} class="monitor-empty">You're all caught up. New notifications will appear here.</p>
      <p :if={@entries != [] and @visible == []} class="monitor-empty">No notifications match this filter.</p>
      <ol class="notification-list"><li :for={entry <- @visible} class={["notification-item", !entry.read && "is-unread"]}>
        <span class={["notification-dot", "kind-#{entry.kind}"]} aria-hidden="true"></span><div class="notification-content"><div class="notification-title"><strong>{entry.title}</strong><span :if={!entry.read} class="notification-unread">Unread</span></div><p>{entry.detail}</p><time>{entry.time}</time><div class="notification-actions"><button type="button" phx-click={JS.push(@on_action, value: %{action: "open", id: entry.id})}>View details</button><button :if={!entry.read} type="button" phx-click={JS.push(@on_action, value: %{action: "read", id: entry.id})}>Mark read</button></div></div><button type="button" class="notification-dismiss" aria-label={"Dismiss #{entry.title}"} phx-click={JS.push(@on_action, value: %{action: "dismiss", id: entry.id})}>×</button>
      </li></ol>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:data, :map, required: true)

  def monitoring_charts(assigns) do
    assigns = assign(assigns, :data, Monitoring.normalize_metrics(assigns.data))

    ~H"""
    <section id={@id} class="monitor-panel monitoring-overview" aria-label="Factory monitoring">
      <header class="monitor-heading"><div><p class="monitor-kicker">FACTORY HEALTH</p><h3>Monitoring overview</h3><p class="monitor-subtitle">Fictional snapshot · 09:00–10:15 · 15-minute intervals</p></div><span class="monitor-badge">Sample data</span></header>
      <p :if={@data.status == :failed} class="monitor-empty" role="alert">Monitoring data could not be loaded. Try again when the source is available.</p>
      <p :if={@data.status == :empty} class="monitor-empty">No monitoring data is available for this period.</p>
      <p :if={@data.status == :partial} class="monitor-notice" role="status">Some metrics are unavailable. Showing the data received.</p>
      <div :if={@data.status in [:ok, :partial]} class="monitor-body">
        <div class="monitor-stats"><article class="monitor-stat"><span>Worker occupancy</span><strong :if={@data.workers_total && @data.workers_total > 0}>{@data.workers_busy} <small>/ {@data.workers_total} workers</small></strong><strong :if={!@data.workers_total || @data.workers_total <= 0}>Unavailable</strong><LiveforgeUI.UtilityPrimitives.meter :if={@data.workers_total && @data.workers_total > 0} id={@id <> "-occupancy"} label="Worker capacity" min={0} max={@data.workers_total} value={@data.workers_busy} unit=" workers"/></article>
          <article class="monitor-stat"><span>Run outcomes</span><strong :if={@data.outcomes}>{@data.outcomes.passed} <small>passed</small></strong><p :if={@data.outcomes}>{@data.outcomes.failed} failed · {@data.outcomes.cancelled} cancelled</p><strong :if={!@data.outcomes}>Unavailable</strong></article></div>
        <div :if={@data.points != []} class="monitor-trends"><.trend title="Queue wait" unit="min" field={:wait} points={@data.points}/><.trend title="Run duration" unit="min" field={:duration} points={@data.points}/><.trend title="Throughput" unit="runs / 15 min" field={:throughput} points={@data.points}/></div>
        <p :if={@data.points == []} class="monitor-empty">Trend data is unavailable for this period.</p>
        <details :if={@data.points != []} class="monitor-table"><summary>View trend data table</summary><div class="monitor-table-scroll"><table><caption>Fictional factory metrics by 15-minute interval</caption><thead><tr><th scope="col">Time</th><th scope="col">Queue wait (min)</th><th scope="col">Run duration (min)</th><th scope="col">Throughput (runs / 15 min)</th></tr></thead><tbody><tr :for={point <- @data.points}><th scope="row">{point.time}</th><td>{point.wait}</td><td>{point.duration}</td><td>{point.throughput}</td></tr></tbody></table></div></details>
      </div>
    </section>
    """
  end

  attr(:title, :string, required: true)
  attr(:unit, :string, required: true)
  attr(:field, :atom, required: true)
  attr(:points, :list, required: true)

  defp trend(assigns) do
    assigns = assign(assigns, :latest, Map.fetch!(List.last(assigns.points), assigns.field))

    ~H"""
    <article class="monitor-trend"><span>{@title}</span><strong>{@latest} <small>{@unit}</small></strong><svg viewBox="0 0 200 64" preserveAspectRatio="none" aria-hidden="true" focusable="false"><line x1="0" y1="60" x2="200" y2="60" class="monitor-gridline"/><polyline points={coordinates(@points, @field)} class="monitor-line"/></svg><div class="monitor-axis"><span>{hd(@points).time}</span><span>{List.last(@points).time}</span></div></article>
    """
  end

  defp coordinates(points, field) do
    values = Enum.map(points, &Map.fetch!(&1, field))
    top = max(Enum.max(values), 1)
    denominator = max(length(values) - 1, 1)

    values
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {value, i} ->
      "#{Float.round(i * 200 / denominator, 2)},#{Float.round(60 - value / top * 52, 2)}"
    end)
  end
end
