defmodule LiveforgeWeb.InboxComponents do
  @moduledoc "Caller-owned operator inbox; callers provide entries and filter state."
  use Phoenix.Component
  alias Liveforge.Inbox

  attr(:id, :string, required: true)
  attr(:entries, :list, required: true)
  attr(:filter, :string, default: "all")
  attr(:patch, :boolean, default: true)

  def operator_inbox(assigns) do
    filter = Inbox.filter(assigns.filter)
    assigns = assign(assigns, filter: filter, visible: Inbox.visible(assigns.entries, filter))

    ~H"""
    <section id={@id} class="operator-inbox" aria-label="Operator inbox">
      <nav class="inbox-filters" aria-label="Filter inbox">
        <.link :for={{value, label} <- [{"all", "All"}, {"blocked", "Blocked"}, {"clarification", "Clarifications"}, {"approval", "Approvals"}]}
          patch={if @patch, do: Inbox.path(value)} href={unless @patch, do: Inbox.path(value)}
          aria-current={if @filter == value, do: "page"} class={@filter == value && "is-active"}>
          {label} <span>{length(Inbox.visible(@entries, value))}</span>
        </.link>
      </nav>
      <p :if={@visible == []} class="inbox-empty" role="status">
        {if @filter == "all", do: "No items need attention.", else: "No #{filter_label(@filter)} need attention."}
      </p>
      <ul :if={@visible != []} class="inbox-list">
        <li :for={entry <- @visible} class="inbox-item" id={@id <> "-" <> entry.id}>
          <div class="inbox-item-main">
            <span class={"inbox-kind inbox-kind--#{entry.kind}"}>{kind_label(entry.kind)}</span>
            <h2>{entry.title}</h2>
            <p>{entry.detail}</p>
            <div class="inbox-meta"><span>{entry.source}</span><span>Run #{entry.run_id}</span><span>Task #{entry.task_id}</span></div>
          </div>
          <div class="inbox-actions">
            <a class="inbox-primary" href={"/sessions/#{entry.session_id}"}>{entry.session_label} <span aria-hidden="true">↗</span></a>
            <a href={"/factory/runs?selected=#{entry.run_id}"}>View run</a>
            <a href={"/factory/tasks?selected=#{entry.task_id}"}>View task</a>
          </div>
        </li>
      </ul>
    </section>
    """
  end

  defp kind_label("blocked"), do: "Blocked run"
  defp kind_label("clarification"), do: "Clarification"
  defp kind_label("approval"), do: "Pending approval"
  defp filter_label("blocked"), do: "blocked runs"
  defp filter_label("clarification"), do: "clarifications"
  defp filter_label("approval"), do: "approvals"
end
