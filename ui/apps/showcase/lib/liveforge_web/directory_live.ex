defmodule LiveforgeWeb.DirectoryLive do
  @moduledoc "Filterable, URL-addressable factory directory previews."

  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.DirectoryComponents
  import LiveforgeWeb.RecordComponents
  import LiveforgeWeb.TaskViewComponents
  alias Liveforge.{Directory, PullRequests, TaskIntakeStore, WorkerStore}

  @titles %{
    tasks: {"Tasks", "Find work, inspect progress, and open the associated run."},
    runs: {"Runs", "Browse execution history and open a session to see its output."},
    agents: {"Agents", "Inspect worker assignments and recent activity."}
  }

  def mount(_, _, socket) do
    if connected?(socket) do
      WorkerStore.subscribe()
      if socket.assigns.live_action == :tasks, do: TaskIntakeStore.subscribe()
    end

    {:ok, socket}
  end

  def handle_params(params, _uri, socket) do
    page = socket.assigns.live_action
    {title, subtitle} = Map.fetch!(@titles, page)

    {:noreply,
     assign(socket, directory: Directory.state(page, params), title: title, subtitle: subtitle)}
  end

  def handle_event("directory_filter", params, socket) when is_map(params) do
    %{page: page, filters: previous, facets: facets} = socket.assigns.directory
    keys = ["q" | Enum.map(facets, &elem(&1, 0))]

    state =
      Directory.state(
        page,
        Map.merge(Map.drop(previous, keys ++ ["selected"]), Map.take(params, keys))
      )

    {:noreply, push_patch(socket, to: Directory.path(page, state.filters), replace: true)}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def handle_info(
        :preview_tasks_changed,
        %{assigns: %{directory: %{page: :tasks, filters: filters}}} = socket
      ) do
    {:noreply, assign(socket, :directory, Directory.state(:tasks, filters))}
  end

  def handle_info(
        :preview_workers_changed,
        %{assigns: %{directory: %{page: page, filters: filters}}} = socket
      ) do
    {:noreply, assign(socket, :directory, Directory.state(page, filters))}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <.factory_shell current={@directory.page} title={@title} subtitle={@subtitle}>
      <:action :if={@directory.page in [:tasks, :agents]}>
        <a :if={@directory.page == :tasks} class="directory-action directory-action--primary" href={intake_path(@directory.filters)}>New task</a>
        <a :if={@directory.page == :agents} class="directory-action directory-action--primary" href="/factory/agents/manage">Add worker</a>
      </:action>
      <p :if={Phoenix.Flash.get(@flash, :info)} class="directory-preview-note" role="status">{Phoenix.Flash.get(@flash, :info)}</p>
      <p class="directory-preview-note muted small">Sample factory data. Open a run to explore its simulated session.</p>
      <.directory_view directory={@directory} />
    </.factory_shell>
    """
  end

  attr(:directory, :map, required: true)
  attr(:id, :string, default: "directory")
  attr(:patch, :boolean, default: true)

  def directory_view(assigns) do
    selected = assigns.directory.selected
    page = assigns.directory.page
    filters = assigns.directory.filters

    rows =
      Enum.map(
        assigns.directory.rows,
        &Map.put(&1, :path, Directory.path(page, Map.put(filters, "selected", &1.id)))
      )

    assigns =
      assign(assigns,
        selected: selected,
        page: page,
        filters: filters,
        rows: rows,
        clear_path: Directory.path(page, Map.take(filters, ["view", "scope", "sort"])),
        back_path: Directory.path(page, Map.delete(filters, "selected"))
      )

    ~H"""
    <.record_browser id={@id <> "-browser"} back_path={@back_path} back_label={"Back to #{@page}"} patch={@patch}>
      <:results>
        <.task_totals :if={@page == :tasks} totals={@directory.totals} />
        <div class="directory-controls">
          <.filter_form page={@page} filters={@filters} facets={@directory.facets} live={@patch} clear_path={@clear_path} />
          <.view_switch :if={@page == :tasks} label="Task view" patch={@patch} options={switch_options(:tasks, @filters, "view", "Board", "board", "List")} />
          <.view_switch :if={@page == :runs} label="Run scope" patch={@patch} options={switch_options(:runs, @filters, "scope", "Live", "live", "All")} />
        </div>
        <.task_board :if={@page == :tasks && @filters["view"] == "board"} id={@id <> "-board"} tasks={@rows} selected_id={@selected && @selected.id} link_mode={if @patch, do: :patch, else: :href} />
        <.task_table :if={@page == :tasks && @filters["view"] != "board"} id={@id <> "-tasks"} tasks={@rows} selected_id={@selected && @selected.id} link_mode={if @patch, do: :patch, else: :href} />
        <.runs_table :if={@page == :runs} rows={@rows} selected={@selected} filters={@filters} patch={@patch} />
        <.agents_list :if={@page == :agents} rows={@rows} selected={@selected} patch={@patch} />
      </:results>
      <:detail :if={@selected}>
        <.directory_detail id={@id <> "-selected"} page={@page} record={@selected} />
      </:detail>
    </.record_browser>
    """
  end

  defp switch_options(page, filters, key, first, value, second) do
    [
      %{
        label: first,
        href: Directory.path(page, Map.put(filters, key, value)),
        current?: filters[key] == value
      },
      %{
        label: second,
        href: Directory.path(page, Map.delete(filters, key)),
        current?: is_nil(filters[key])
      }
    ]
  end

  attr(:page, :atom, required: true)
  attr(:filters, :map, required: true)
  attr(:facets, :list, required: true)
  attr(:live, :boolean, required: true)
  attr(:clear_path, :string, required: true)

  defp filter_form(assigns) do
    ~H"""
    <form class="directory-filters" action={Directory.path(@page)} method="get"
          phx-change={if @live, do: "directory_filter"} phx-submit={if @live, do: "directory_filter"} aria-label={"Filter #{@page}"}>
      <input :for={key <- ~w(view scope sort)} :if={@filters[key]} type="hidden" name={key} value={@filters[key]} />
      <label class="directory-search"><span>Search {to_string(@page)}</span>
        <input type="search" name="q" value={@filters["q"]} maxlength="100" phx-debounce="300" placeholder={"Search #{@page}…"} />
      </label>
      <label :for={{key, label, options} <- @facets}>
        <span>{label}</span>
        <select name={key}>
          <option value="">All</option>
          <option :for={{value, text} <- options} value={value} selected={@filters[key] == value}>{text}</option>
        </select>
      </label>
      <button type="submit">Apply</button>
      <.link :if={Enum.any?(["q" | Enum.map(@facets, &elem(&1, 0))], &@filters[&1])} patch={if @live, do: @clear_path}
        href={unless @live, do: @clear_path} class="directory-clear">Clear filters</.link>
    </form>
    """
  end

  defp task_totals(assigns) do
    ~H"""
    <dl class="directory-totals" aria-label="All task counts">
      <div :for={status <- ~w(queued running needs_input completed)}>
        <dt>{Directory.label(status)}</dt><dd>{Map.get(@totals, status, 0)}</dd>
      </div>
    </dl>
    """
  end

  defp runs_table(assigns) do
    ~H"""
    <p :if={@rows == []} class="directory-empty">No runs match these filters.</p>
    <div :if={@rows != []} class="directory-table-scroll" role="region" tabindex="0" aria-label="Run results">
      <table class="directory-table">
        <caption class="sr-only">Matching runs</caption>
        <thead>
          <tr>
            <th scope="col">Run</th><th scope="col">Task</th><th scope="col">Status</th><th scope="col">Agent</th>
            <.sort_header :for={{label, key} <- [{"Duration", "duration"}, {"Started", "started"}]} text={label} key={key} filters={@filters} patch={@patch} />
          </tr>
        </thead>
        <tbody>
          <tr :for={run <- @rows} class={selected?(@selected, run) && "is-selected"}>
            <th scope="row"><.directory_link path={run.path} patch={@patch} current={selected?(@selected, run)}>#{run.id}</.directory_link></th>
            <td>{run.title}</td><td><.directory_status state={run.status} /></td>
            <td><.worker_identity name={run.worker.name} /></td>
            <td>{Directory.duration(run.duration_seconds)}</td><td>{Directory.relative(run.age_minutes)}</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  defp sort_header(assigns) do
    sort = assigns.filters["sort"] || "started_desc"

    {key, direction} =
      case String.split(sort, "_", parts: 2) do
        [key, "asc"] -> {key, "ascending"}
        [key, "desc"] -> {key, "descending"}
      end

    current = if key == assigns.key, do: direction

    next =
      case {assigns.key, current} do
        {"started", "descending"} -> "started_asc"
        {"started", _} -> nil
        {"duration", "descending"} -> "duration_asc"
        {"duration", _} -> "duration_desc"
      end

    path = Directory.path(:runs, Map.put(assigns.filters, "sort", next))
    assigns = assign(assigns, current: current, path: path)

    ~H"""
    <th scope="col" aria-sort={@current}>
      <.directory_link path={@path} patch={@patch}>{@text}<span aria-hidden="true">{if @current == "ascending", do: " ↑", else: if(@current == "descending", do: " ↓", else: " ↕")}</span></.directory_link>
    </th>
    """
  end

  defp agents_list(assigns) do
    ~H"""
    <p :if={@rows == []} class="directory-empty">No agents match these filters.</p>
    <ul :if={@rows != []} class="directory-agents" aria-label="Matching agents">
      <li :for={agent <- @rows} class={selected?(@selected, agent) && "is-selected"}>
        <.directory_link path={agent.path} patch={@patch} current={selected?(@selected, agent)}>
          <.worker_identity name={agent.name} role={agent.role} />
        </.directory_link>
        <.directory_status state={agent.status} />
        <div :if={agent.run}><strong>{agent.run.title}</strong><span class="muted">Run #{agent.run.id}</span></div>
        <span :if={!agent.run} class="muted">No assigned run</span>
      </li>
    </ul>
    """
  end

  attr(:path, :string, required: true)
  attr(:patch, :boolean, required: true)
  attr(:current, :boolean, default: false)
  slot(:inner_block, required: true)

  defp directory_link(assigns) do
    ~H"""
    <.link patch={if @patch, do: @path} href={unless @patch, do: @path} aria-current={if @current, do: "true"}>{render_slot(@inner_block)}</.link>
    """
  end

  defp selected?(nil, _), do: false
  defp selected?(selected, row), do: selected.id == row.id

  defp directory_status(assigns) do
    ~H"""
    <span class={["directory-status", "directory-status--#{Directory.tone(@state)}"]}>{Directory.label(@state)}</span>
    """
  end

  defp directory_detail(%{page: :runs} = assigns) do
    ~H"""
    <.record_detail id={@id} title={"Run ##{@record.id}"} description={@record.title}>
      <:identity><.worker_identity name={@record.worker.name} role={@record.worker.role} /></:identity>
      <:actions>
        <a class="directory-action directory-action--primary" href={session_path(@record.session_id)}>Open session</a>
        <a class="directory-action" href={Directory.path(:tasks, %{"selected" => @record.task_id})}>View task</a>
        <a :if={@record.pull_request} class="directory-action" href={pull_request_path(@record.pull_request)}>View pull request</a>
      </:actions>
      <:facts>
        <dl class="directory-facts">
          <div><dt>Status</dt><dd><.directory_status state={@record.status} /></dd></div>
          <div><dt>Source</dt><dd>{@record.source_ref}</dd></div>
          <div><dt>Duration</dt><dd>{Directory.duration(@record.duration_seconds)}</dd></div>
          <div><dt>Branch</dt><dd><code>{@record.branch}</code></dd></div>
          <div><dt>Current activity</dt><dd>{@record.activity}</dd></div>
        </dl>
      </:facts>
      <h3 class="directory-activity-title">Recent events</h3>
      <.activity_feed id={@id <> "-activity"} events={Directory.recent(@record.session_id)} />
    </.record_detail>
    """
  end

  defp directory_detail(%{page: :tasks} = assigns) do
    run = Directory.state(:runs, %{"selected" => assigns.record.run_id}).selected
    assigns = assign(assigns, :run, run)

    ~H"""
    <.record_detail id={@id} title={@record.title} description={@record.description}>
      <:identity :if={@record.worker}><.worker_identity name={@record.worker.name} role={@record.worker.role} /></:identity>
      <:actions :if={@run || @record.pull_request}>
        <a :if={@run} class="directory-action directory-action--primary" href={Directory.path(:runs, %{"selected" => @run.id})}>Open run</a>
        <a :if={@record.pull_request} class="directory-action" href={pull_request_path(@record.pull_request)}>View pull request</a>
      </:actions>
      <:facts>
        <dl class="directory-facts">
          <div><dt>Status</dt><dd><.directory_status state={@record.status} /></dd></div>
          <div><dt>Priority</dt><dd>{Directory.label(@record.priority)}</dd></div>
          <div><dt>Source</dt><dd>{@record.source}{if @record.source_ref, do: " · " <> @record.source_ref}</dd></div>
          <div :if={!@record.worker}><dt>Worker</dt><dd>Unassigned</dd></div>
          <div :if={@record.pull_request}><dt>Pull request</dt><dd>{@record.pull_request} · awaiting review</dd></div>
          <div :if={Map.get(@record, :repository)}><dt>Repository</dt><dd>{@record.repository}</dd></div>
          <div><dt>Updated</dt><dd>{@record.updated}</dd></div>
        </dl>
      </:facts>
      <div :if={Map.get(@record, :criteria)}>
        <h3 class="directory-activity-title">Acceptance criteria</h3>
        <p class="task-intake-criteria">{@record.criteria}</p>
      </div>
      <h3 class="directory-activity-title">Recent activity</h3>
      <.activity_feed id={@id <> "-activity"} events={Directory.recent(@run && @run.session_id)} />
    </.record_detail>
    """
  end

  defp directory_detail(%{page: :agents} = assigns) do
    ~H"""
    <.record_detail id={@id} title={@record.name} description={@record.role}>
      <:actions>
        <a :if={@record.run} class="directory-action directory-action--primary" href={session_path(@record.run.session_id)}>Open session</a>
        <a :if={@record.run} class="directory-action" href={Directory.path(:runs, %{"selected" => @record.run.id})}>View run</a>
        <a class="directory-action" href={"/factory/agents/manage?worker=" <> URI.encode_www_form(@record.id)}>Manage worker</a>
      </:actions>
      <:facts>
        <dl class="directory-facts">
          <div><dt>Status</dt><dd><.directory_status state={@record.status} /></dd></div>
          <div><dt>Model profile</dt><dd>{@record.model}</dd></div>
          <div><dt>Capacity</dt><dd>{@record.capacity}</dd></div>
          <div><dt>Connection</dt><dd>{Directory.label(@record.connection_status)}</dd></div>
          <div><dt>Last check-in</dt><dd>{@record.last_check_in || "No check-in yet"}</dd></div>
          <div><dt>Latest task</dt><dd>{if @record.run, do: @record.run.title, else: "Unassigned"}</dd></div>
        </dl>
      </:facts>
      <h3 class="directory-activity-title">Recent activity</h3>
      <.activity_feed id={@id <> "-activity"} events={Directory.recent(@record.run && @record.run.session_id)} />
    </.record_detail>
    """
  end

  defp pull_request_path("#" <> id), do: PullRequests.path(%{"selected" => id})

  defp intake_path(%{"view" => "board"}), do: "/factory/tasks/new?view=board"
  defp intake_path(_), do: "/factory/tasks/new"

  defp session_path(id), do: "/sessions/#{id}/observe"
end
