defmodule LiveforgeWeb.DirectorySpecimens do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeWeb.RecordComponents
  import LiveforgeWeb.SettingsComponents
  import LiveforgeWeb.TaskViewComponents
  alias Liveforge.Directory
  alias LiveforgeWeb.{DirectoryLive, SettingsLive}

  @names ~w(record_browser record_detail worker_identity activity_feed view_switch task_board task_table settings_section setting_row integration_status tasks_screen runs_screen agents_screen settings_screen)
  def names, do: @names

  attr(:name, :string, required: true)
  attr(:variant, :string, default: "default")

  def specimen(assigns) do
    assigns = assign(assigns, :sample_id, "sample-#{assigns.name}-#{assigns.variant}")

    ~H"""
    <.show name={@name} variant={@variant} sample_id={@sample_id} />
    """
  end

  defp show(%{name: "record_browser"} = assigns) do
    ~H"""
    <.record_browser id={@sample_id <> "-browser"} back_path="/factory/runs">
      <:results><p class="card directory-empty">Filtered run results</p></:results>
      <:detail :if={@variant != "unselected"}>
        <.record_detail id={@sample_id <> "-selected"} title="Run #1869" description="Fix token refresh expiry handling" />
      </:detail>
    </.record_browser>
    """
  end

  defp show(%{name: "record_detail"} = assigns) do
    ~H"""
    <.record_detail id={@sample_id <> "-record"} title="Run #1869" description="Fix token refresh expiry handling">
      <:identity><.worker_identity name="Wraith-01" role="Builder" /></:identity>
      <:actions><a class="directory-action directory-action--primary" href="/sessions/sf-142/observe">Open session</a></:actions>
      <:facts><dl class="directory-facts"><div><dt>Branch</dt><dd><code>feat/token-refresh</code></dd></div><div><dt>Duration</dt><dd>18m 9s</dd></div></dl></:facts>
    </.record_detail>
    """
  end

  defp show(%{name: "worker_identity"} = assigns) do
    ~H"""
    <.worker_identity name="Wraith-01" role={if @variant != "compact", do: "Builder"} />
    """
  end

  defp show(%{name: "activity_feed"} = assigns) do
    ~H"""
    <.activity_feed id={@sample_id <> "-activity"} events={if @variant == "empty", do: [], else: Directory.recent("sf-142")} />
    """
  end

  defp show(%{name: "view_switch"} = assigns) do
    ~H"""
    <.view_switch label="Run scope" options={[
      %{label: "Live", href: "/factory/runs?scope=live", current?: @variant == "live"},
      %{label: "All", href: "/factory/runs", current?: @variant != "live"}
    ]} />
    """
  end

  defp show(%{name: name} = assigns) when name in ~w(task_board task_table) do
    filters = if assigns.variant == "empty", do: %{"q" => "no matches"}, else: %{}
    state = Directory.state(:tasks, filters)

    rows =
      Enum.map(
        state.rows,
        &Map.put(
          &1,
          :path,
          Directory.path(:tasks, %{
            "selected" => &1.id,
            "view" => if(name == "task_board", do: "board")
          })
        )
      )

    assigns = assign(assigns, :tasks, rows)

    ~H"""
    <.task_board :if={@name == "task_board"} id={@sample_id <> "-board"} tasks={@tasks} selected_id="142" link_mode={:href} />
    <.task_table :if={@name == "task_table"} id={@sample_id <> "-table"} tasks={@tasks} selected_id="142" link_mode={:href} />
    """
  end

  defp show(%{name: "settings_section"} = assigns) do
    ~H"""
    <.settings_section id={@sample_id <> "-section"} title="Appearance" description="Choose the preview accent.">
      <.setting_row title="Accent theme" description="Applied to the workspace on this device.">
        <LiveforgeUI.ThemeComponents.theme_picker id={@sample_id <> "-accent"} />
      </.setting_row>
    </.settings_section>
    """
  end

  defp show(%{name: "setting_row"} = assigns) do
    ~H"""
    <div class="settings-section-body">
      <.setting_row title="Concurrent workers" description="Maximum number of workers active at once.">
        <label for={@sample_id <> "-workers"} class="sr-only">Concurrent workers</label>
        <select id={@sample_id <> "-workers"}><option>2</option><option selected>4</option><option>8</option></select>
      </.setting_row>
    </div>
    """
  end

  defp show(%{name: "integration_status"} = assigns) do
    assigns =
      assign(
        assigns,
        :status,
        case assigns.variant do
          "connected" -> :connected
          "attention" -> :attention
          _ -> :disconnected
        end
      )

    ~H"""
    <div class="settings-section-body">
      <.integration_status name="Source control" description="Repository and pull request metadata." status={@status} />
    </div>
    """
  end

  defp show(%{name: "settings_screen"} = assigns) do
    ~H"""
    <a class="directory-action" href="/factory/settings">Open interactive settings</a>
    {SettingsLive.render_content(Map.put(SettingsLive.preview(), :interactive, false))}
    """
  end

  defp show(assigns) do
    {page, params} =
      case {assigns.name, assigns.variant} do
        {"tasks_screen", "board"} -> {:tasks, %{"view" => "board"}}
        {"tasks_screen", _} -> {:tasks, %{"selected" => "142"}}
        {"runs_screen", "live"} -> {:runs, %{"scope" => "live"}}
        {"runs_screen", _} -> {:runs, %{"selected" => "1869"}}
        {"agents_screen", "empty"} -> {:agents, %{"q" => "no matches"}}
        {"agents_screen", _} -> {:agents, %{"selected" => "worker-1"}}
      end

    assigns = assign(assigns, page: page, directory: Directory.state(page, params))

    ~H"""
    <a class="directory-action" href={Directory.path(@page, @directory.filters)}>Open live {@page} preview</a>
    <DirectoryLive.directory_view id={@sample_id} directory={@directory} patch={false} />
    """
  end
end
