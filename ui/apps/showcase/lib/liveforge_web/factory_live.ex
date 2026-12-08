defmodule LiveforgeWeb.FactoryLive do
  @moduledoc "Composed factory workspace. Every metric, model and notification is sample data."
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.OperationComponents
  import LiveforgeWeb.WorkflowComponents
  import LiveforgeWeb.InsightComponents
  import LiveforgeWeb.NavigationComponents
  import LiveforgeWeb.MonitoringComponents
  alias Liveforge.{FactoryInsights, Monitoring, Navigation}
  alias PetalComponents.Button

  def mount(_, _, socket) do
    {:ok,
     assign(socket,
       operations_table: Liveforge.Operations.table_fixture("default"),
       navigation_values: Navigation.defaults(),
       navigation_saved: Navigation.defaults(),
       navigation_errors: %{},
       navigation_notice: "Changes are a local preview.",
       navigation_readonly: false,
       notification_entries: Monitoring.notifications(),
       notification_filter: "all",
       factory_attention: false,
       factory_agents: FactoryInsights.attributes("subagent_activity", "default"),
       factory_context: FactoryInsights.attributes("context_metrics", "default"),
       factory_monitoring: Monitoring.metrics()
     )
     |> assign(Liveforge.Workflow.defaults())}
  end

  def handle_event(event, params, socket)
      when event in ~w(navigation_go navigation_validate navigation_save navigation_reset),
      do: LiveforgeWeb.NavigationComponents.handle_demo_event(event, params, socket)

  def handle_event(event, params, socket)
      when event in ~w(delivery_filter delivery_select history_select artifact_select),
      do: workflow_event(socket, event, params)

  def handle_event("operations-table", params, socket), do: table_event(socket, params)

  def handle_event("notification_action", params, socket), do: notification_event(socket, params)

  def handle_event("factory_advance", _, socket) do
    attention = !socket.assigns.factory_attention

    entry = %{
      id: "factory-snapshot",
      kind: if(attention, do: :danger, else: :success),
      title:
        if(attention, do: "Verification needs attention", else: "Sample worker pool recovered"),
      detail: "The sample snapshot changed. No agent or infrastructure action was executed.",
      time: "Demo event",
      read: false,
      destination: "/gallery/monitoring_charts"
    }

    entries =
      Monitoring.retain([
        entry | Enum.reject(socket.assigns.notification_entries, &(&1.id == entry.id))
      ])

    {:noreply,
     socket
     |> assign(
       factory_attention: attention,
       factory_agents:
         FactoryInsights.attributes(
           "subagent_activity",
           if(attention, do: "failed", else: "default")
         ),
       factory_context:
         FactoryInsights.attributes(
           "context_metrics",
           if(attention, do: "overlimit", else: "default")
         ),
       factory_monitoring:
         Monitoring.fixture("monitoring_charts", if(attention, do: "partial", else: "default")).data,
       notification_entries: entries
     )
     |> LiveforgeWeb.MonitoringComponents.notify(entry)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def table_event(socket, params) do
    table = socket.assigns.operations_table
    next = Liveforge.Operations.transition(table.rows, table.state, params)
    {:noreply, assign(socket, :operations_table, %{table | state: next})}
  end

  def workflow_event(socket, event, params) do
    next = Liveforge.Workflow.transition(socket.assigns, event, params)
    {:noreply, assign(socket, Map.take(next, Liveforge.Workflow.keys()))}
  end

  @doc false
  def notification_event(socket, %{"action" => "filter", "filter" => filter})
      when filter in ~w(all unread failed),
      do: {:noreply, assign(socket, :notification_filter, filter)}

  def notification_event(socket, %{"action" => "filter"}), do: {:noreply, socket}

  def notification_event(socket, %{"action" => "toast", "id" => id}) do
    case Enum.find(socket.assigns.notification_entries, &(&1.id == id)) do
      nil -> {:noreply, socket}
      entry -> {:noreply, LiveforgeWeb.MonitoringComponents.notify(socket, entry)}
    end
  end

  def notification_event(socket, params) do
    {entries, path} = Monitoring.transition(socket.assigns.notification_entries, params)
    socket = assign(socket, :notification_entries, entries)
    {:noreply, if(path, do: push_navigate(socket, to: path), else: socket)}
  end

  def render(assigns) do
    ~H"""
    <div id="workspace" phx-hook="Workspace" class="workspace liveforge-ui" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <header class="topbar"><div class="row"><a href="/" class="small muted">Operations</a><a href="/sessions" class="small muted">Sessions</a><a href="/gallery" class="small muted">Catalog</a><a href="/storybook" class="small muted">Storybook</a></div><div class="controls"><.theme_picker id="accent" label="Accent"/><button class="secondary compact" data-theme-toggle aria-label="Toggle light and dark theme">◐ Theme</button><span id="connection" class="connection small" role="status">● Live</span></div></header>
      <div class="factory-shell"><.navigation_sidebar id="factory-sidebar" current_path="/factory"/><main id="main" class="factory-page">{render_content(assigns)}</main></div>
    </div>
    """
  end

  def render_content(assigns) do
    ~H"""
    <div id="factory-workspace" class="factory-workspace petal-scope">
      <div class="page-heading"><div><span class="eyebrow">SOFTWARE FACTORY / WORKSPACE</span><h1>Work in motion<span class="heading-dot">.</span></h1><p class="muted">Inspect delegated work, review resource usage, and shape the next run.</p></div><Button.button variant="outline" phx-click="factory_advance">{if @factory_attention, do: "Show healthy snapshot", else: "Show attention snapshot"}</Button.button></div>
      <p class="factory-sample-note">Interactive sample data. Settings, toasts and snapshots are local previews; no model provider or agent harness is connected.</p>
      <div class="factory-navigation"><.command_palette id="factory-command" commands={Navigation.commands()} inline={false}/><div class="factory-quick-links"><a href="/sessions/sf-142/observe">Observe active session ↗</a><a href="/sessions/sf-142">Session controls ↗</a><a href="/workbench">Open AI review workbench ↗</a><a href="/gallery">Browse component prototypes ↗</a><a href="/login">Login preview ↗</a></div></div>
      <section class="factory-table-section"><div class="section-title"><h2>Operational work items</h2><span class="muted small">Separate sample inventory</span></div><.operations_table id="factory-operations-table" {@operations_table}/></section>
      <.factory_workflow id="factory-delivery" state={assigns}/>
      <div class="factory-primary-grid"><.subagent_activity id="factory-agents" {@factory_agents}/><.context_metrics id="factory-context" {@factory_context}/></div>
      <.monitoring_charts id="factory-monitoring" data={@factory_monitoring}/>
      <div class="factory-secondary-grid"><.advanced_forms id="factory-settings" values={@navigation_values} errors={@navigation_errors} notice={@navigation_notice} readonly={@navigation_readonly}/><div class="stack"><.notifications id="factory-notifications" entries={@notification_entries} filter={@notification_filter}/><Button.button :if={@notification_entries != []} variant="outline" phx-click="notification_action" phx-value-action="toast" phx-value-id={hd(@notification_entries).id}>Preview latest toast</Button.button></div></div>
      <.toast_group id="factory-toast-group"/>
    </div>
    """
  end
end
