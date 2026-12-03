defmodule LiveforgeWeb.TaskViewComponents do
  @moduledoc "Task list and status board presentations."
  use Phoenix.Component
  import LiveforgeWeb.RecordComponents, only: [worker_identity: 1]

  @columns [
    {"queued", "Queued"},
    {"running", "Running"},
    {"needs_input", "Needs input"},
    {"ready_for_review", "Ready for review"},
    {"completed", "Completed"}
  ]

  attr(:id, :string, required: true)
  attr(:tasks, :list, default: [])
  attr(:selected_id, :any, default: nil)
  attr(:link_mode, :atom, default: :patch, values: [:patch, :href])

  def task_board(assigns) do
    known = Enum.map(@columns, &elem(&1, 0))

    extra =
      assigns.tasks
      |> Enum.map(&to_string(&1.status))
      |> Enum.uniq()
      |> Enum.reject(&(&1 in known))
      |> Enum.map(&{&1, label(&1)})

    columns =
      Enum.reject(@columns, fn {status, _} ->
        status == "completed" and tasks_in(assigns.tasks, status) == []
      end)

    assigns = assign(assigns, :columns, columns ++ extra)

    ~H"""
    <div id={@id} class="task-board" role="region" aria-label="Tasks by status" tabindex="0">
      <section :for={{status, title} <- @columns} class="task-board__column" aria-labelledby={@id <> "-" <> status}>
        <div class="task-board__heading">
          <h2 id={@id <> "-" <> status}><span class={["task-status-dot", "task-status-dot--" <> status]}></span><%= title %></h2>
          <span class="task-board__count" aria-label={"#{length(tasks_in(@tasks, status))} tasks"}><%= length(tasks_in(@tasks, status)) %></span>
        </div>
        <div class="task-board__cards">
          <.task_card :for={task <- tasks_in(@tasks, status)} task={task} selected={task.id == @selected_id} link_mode={@link_mode} />
          <p :if={tasks_in(@tasks, status) == []} class="task-board__empty">No matching tasks</p>
        </div>
      </section>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:tasks, :list, default: [])
  attr(:selected_id, :any, default: nil)
  attr(:link_mode, :atom, default: :patch, values: [:patch, :href])

  def task_table(assigns) do
    ~H"""
    <div id={@id} class="task-table-wrap" role="region" aria-label="Task results" tabindex="0">
      <table class="task-table">
        <thead><tr><th scope="col">Task</th><th scope="col">Status</th><th scope="col">Priority</th><th scope="col">Source</th><th scope="col">Agent</th><th scope="col">Updated</th></tr></thead>
        <tbody>
          <tr :for={task <- @tasks} class={task.id == @selected_id && "is-selected"}>
            <td><.task_link task={task} link_mode={@link_mode} selected={task.id == @selected_id} class="task-table__title"><%= task.title %></.task_link><span class="task-table__description"><%= task.description %></span></td>
            <td><.status status={task.status} /></td>
            <td><.priority priority={task.priority} /></td>
            <td><.source task={task} /></td>
            <td><.worker worker={task.worker} /></td>
            <td class="task-table__updated"><%= task.updated %></td>
          </tr>
          <tr :if={@tasks == []}><td colspan="6" class="task-table__empty">No matching tasks</td></tr>
        </tbody>
      </table>
    </div>
    """
  end

  attr(:task, :map, required: true)
  attr(:selected, :boolean, default: false)
  attr(:link_mode, :atom, required: true)

  defp task_card(assigns) do
    ~H"""
    <article class={["task-card", @selected && "is-selected"]}>
      <div class="task-card__top"><.source task={@task} /><.priority priority={@task.priority} /></div>
      <.task_link task={@task} selected={@selected} link_mode={@link_mode} class="task-card__title"><%= @task.title %></.task_link>
      <p class="task-card__description"><%= @task.description %></p>
      <div class="task-card__footer"><.worker worker={@task.worker} /><span><%= @task.updated %></span></div>
      <p :if={Map.get(@task, :run_label)} class="task-card__run"><%= @task.run_label %></p>
    </article>
    """
  end

  attr(:task, :map, required: true)
  attr(:selected, :boolean, default: false)
  attr(:link_mode, :atom, required: true)
  attr(:class, :string, default: nil)
  slot(:inner_block, required: true)

  defp task_link(assigns) do
    ~H"""
    <.link :if={@link_mode == :patch} patch={@task.path} class={@class} aria-current={if @selected, do: "page"}><%= render_slot(@inner_block) %></.link>
    <.link :if={@link_mode == :href} href={@task.path} class={@class} aria-current={if @selected, do: "page"}><%= render_slot(@inner_block) %></.link>
    """
  end

  attr(:status, :any, required: true)

  defp status(assigns) do
    ~H"""
    <span class={["task-status", "task-status--" <> to_string(@status)]}><span class={["task-status-dot", "task-status-dot--" <> to_string(@status)]}></span><%= label(@status) %></span>
    """
  end

  attr(:priority, :any, required: true)

  defp priority(assigns) do
    ~H"""
    <span class={["task-priority", "task-priority--" <> to_string(@priority)]}><%= label(@priority) %></span>
    """
  end

  attr(:task, :map, required: true)

  defp source(assigns) do
    ~H"""
    <span class="task-source"><span><%= @task.source %></span><span class="task-source__ref"><%= @task.source_ref %></span></span>
    """
  end

  attr(:worker, :map, required: true)

  defp worker(%{worker: nil} = assigns) do
    ~H"""
    <span class="muted">Unassigned</span>
    """
  end

  defp worker(assigns) do
    ~H"""
    <.worker_identity name={@worker.name} role={Map.get(@worker, :role)} image_src={Map.get(@worker, :image_src)} image_alt={Map.get(@worker, :image_alt, "")} />
    """
  end

  defp tasks_in(tasks, status), do: Enum.filter(tasks, &(to_string(&1.status) == status))
  defp label(value), do: value |> to_string() |> String.replace("_", " ") |> String.capitalize()
end
