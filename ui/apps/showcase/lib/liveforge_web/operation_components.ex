defmodule LiveforgeWeb.OperationComponents do
  @moduledoc "Operational table and native navigation wrappers."
  use Phoenix.Component
  alias Liveforge.Operations
  alias PetalComponents.DataTable.State
  import PetalComponents.DataTable, only: [data_table: 1]

  attr(:id, :string, required: true)
  attr(:rows, :list, default: [])
  attr(:state, :any, default: %State{})
  attr(:loading, :boolean, default: false)
  attr(:on_change, :string, default: "operations-table")

  def operations_table(assigns) do
    {rows, state} = Operations.page(assigns.rows, assigns.state)
    assigns = assign(assigns, rows: rows, state: state)

    ~H"""
    <section class="operations-table petal-scope" aria-labelledby={@id <> "-heading"}>
      <h2 id={@id <> "-heading"}>Operational sessions</h2>
      <.data_table id={@id} rows={@rows} state={@state} on_change={@on_change} loading={@loading} searchable={true} search_placeholder="Search sessions" page_size_options={[5, 10, 20]} no_results_text="No sessions to show" no_filtered_results_text="No sessions match your search">
        <:empty>
          <div class="pc-data-table__empty" role="status">
            <%= if @state.search not in [nil, ""] do %>
              No sessions match your search
            <% else %>
              No sessions to show
            <% end %>
          </div>
        </:empty>
        <:col :let={row} field={:name} label="Session" sortable={true}>
          <a :if={Operations.session_path(row.id)} href={Operations.session_path(row.id)}><%= row.name %></a>
          <span :if={!Operations.session_path(row.id)}><%= row.name %></span>
        </:col>
        <:col :let={row} field={:status} label="Status" sortable={true}><%= row.status %></:col>
        <:col :let={row} field={:owner} label="Owner" sortable={true}><%= row.owner %></:col>
      </.data_table>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:current_path, :string, default: "/")
  attr(:variant, :string, default: "default")

  def navigation_sidebar(assigns) do
    assigns =
      assign(assigns, :routes, if(assigns.variant == "empty", do: [], else: Operations.routes()))

    ~H"""
    <div class={["operations-navigation", @variant == "compact" && "operations-navigation--compact"]}>
      <nav class="operations-navigation__desktop" aria-label="Primary navigation">
        <.navigation_content routes={@routes} current_path={@current_path} />
      </nav>
      <details class="operations-navigation__mobile" id={@id <> "-mobile"}>
        <summary>Navigation</summary>
        <nav aria-label="Mobile primary navigation"><.navigation_content routes={@routes} current_path={@current_path} /></nav>
      </details>
    </div>
    """
  end

  attr(:routes, :list, required: true)
  attr(:current_path, :string, required: true)

  defp navigation_content(assigns) do
    ~H"""
    <div class="operations-navigation__heading">Liveforge</div>
    <details open :if={@routes != []}>
      <summary>Workspace</summary>
      <ul>
        <li :for={{label, path} <- @routes}><a href={path} aria-current={if @current_path == path, do: "page"}><%= label %></a></li>
      </ul>
    </details>
    <p :if={@routes == []}>No navigation items available.</p>
    """
  end
end
