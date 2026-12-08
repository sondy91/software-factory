defmodule LiveforgeWeb.DeliveryComponents do
  @moduledoc "Caller-owned queue and run history views. No execution actions are performed."
  use Phoenix.Component
  import LiveforgeUI.StructureComponents, only: [table: 1]
  alias Liveforge.Delivery
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:tasks, :list, default: [])
  attr(:query, :string, default: "")
  attr(:status, :string, default: "all")
  attr(:selected_id, :string, default: nil)
  attr(:on_filter, :string, default: "delivery_filter")
  attr(:on_select, :string, default: "delivery_select")

  def task_queue(assigns) do
    tasks = Delivery.tasks(assigns.tasks)
    query = Delivery.query(assigns.query)
    status = Delivery.status(assigns.status)

    assigns =
      assign(assigns,
        tasks: tasks,
        query: query,
        status: status,
        visible: Delivery.visible(tasks, query, status),
        selected_id: Delivery.selected_id(tasks, assigns.selected_id)
      )

    ~H"""
    <section id={@id} class="card petal-scope delivery-card" aria-label="Task queue">
      <header class="delivery-heading"><div><span class="delivery-kicker">DELIVERY</span><h3>Task queue</h3><p>Tasks reported by this factory</p></div><span class="delivery-count">{length(@tasks)} tasks</span></header>
      <form class="delivery-filters" phx-change={@on_filter} phx-submit={@on_filter}>
        <input type="hidden" name="action" value="filter" />
        <label>Search tasks<input type="search" name="query" value={@query} maxlength="100" placeholder="Search title, owner or ID" /></label>
        <label>Status<select name="status"><option :for={{label, value} <- [{"All statuses", "all"}, {"Queued", "queued"}, {"Running", "running"}, {"Blocked", "blocked"}, {"Complete", "complete"}, {"Failed", "failed"}]} value={value} selected={@status == value}>{label}</option></select></label>
        <PetalComponents.Button.button type="submit" color="gray" variant="outline" size="sm">Apply filters</PetalComponents.Button.button>
      </form>
      <p :if={@tasks == []} class="delivery-empty">No tasks reported yet.</p>
      <p :if={@tasks != [] and @visible == []} class="delivery-empty">No tasks match these filters.</p>
      <.table :if={@visible != []} id={@id <> "-table"} caption="Tasks matching the current filters" caption_hidden rows={@visible} row_attrs={fn task -> %{class: task.id == @selected_id && "is-selected"} end}>
        <:col :let={task} label="Task" row_header><strong>{task.title}</strong><span class="delivery-meta">{task.id}</span></:col>
        <:col :let={task} label="Status"><span class={"delivery-status status-#{task.status}"}>{task.status}</span></:col>
        <:col :let={task} label="Owner">{task.owner}</:col>
        <:col :let={task} label="Session"><a :if={task.session_id} href={"/sessions/" <> task.session_id}>View session<span class="delivery-sr"> for {task.title}</span></a><span :if={!task.session_id}>Unavailable</span></:col>
        <:col :let={task} label="Selection"><PetalComponents.Button.button type="button" color="gray" variant="outline" size="sm" aria-pressed={to_string(task.id == @selected_id)} aria-label={"Select #{task.title}"} phx-click={JS.push(@on_select, value: %{action: "select", id: task.id})}>{if task.id == @selected_id, do: "Selected", else: "Select"}</PetalComponents.Button.button></:col>
      </.table>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:attempts, :list, default: [])
  attr(:selected_id, :string, default: nil)
  attr(:on_select, :string, default: "history_select")

  def run_history(assigns) do
    attempts = Delivery.attempts(assigns.attempts)

    assigns =
      assign(assigns,
        attempts: attempts,
        selected_id: Delivery.selected_id(attempts, assigns.selected_id)
      )

    ~H"""
    <section id={@id} class="card petal-scope delivery-card" aria-label="Run history">
      <header class="delivery-heading"><div><span class="delivery-kicker">DELIVERY</span><h3>Run history</h3><p>Reported attempts and outcomes</p></div><span class="delivery-count">{length(@attempts)} attempts</span></header>
      <p :if={@attempts == []} class="delivery-empty">No attempts reported yet.</p>
      <ol :if={@attempts != []} class="delivery-history"><li :for={attempt <- @attempts} class={["delivery-attempt", attempt.id == @selected_id && "is-selected"]}>
        <div class="delivery-attempt-head"><div><strong>{attempt.title}</strong><span class="delivery-meta">{attempt.id}</span></div><span class={"delivery-status status-#{attempt.outcome}"}>{attempt.outcome}</span></div>
        <dl><div><dt>Duration</dt><dd>{Delivery.format_duration(attempt.duration_seconds)}</dd></div><div><dt>Commit</dt><dd>{attempt.commit}</dd></div></dl>
        <div class="delivery-actions"><PetalComponents.Button.button type="button" color="gray" variant="outline" size="sm" aria-pressed={to_string(attempt.id == @selected_id)} aria-label={"Select #{attempt.title}"} phx-click={JS.push(@on_select, value: %{action: "select", id: attempt.id})}>{if attempt.id == @selected_id, do: "Selected", else: "Select"}</PetalComponents.Button.button><a :if={attempt.session_id} href={"/sessions/" <> attempt.session_id}>View session<span class="delivery-sr"> for {attempt.title}</span></a><span :if={!attempt.session_id}>Session unavailable</span></div>
        <details><summary>Attempt summary<span class="delivery-sr"> for {attempt.title}</span></summary><p>{attempt.summary}</p></details>
      </li></ol>
    </section>
    """
  end
end
