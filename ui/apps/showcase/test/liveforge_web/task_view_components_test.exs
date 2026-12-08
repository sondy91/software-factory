defmodule LiveforgeWeb.TaskViewComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]
  alias LiveforgeWeb.TaskViewComponents

  defp task(status) do
    %{
      id: "task-1",
      title: "Review deployment",
      description: "Check the release",
      status: status,
      priority: "high",
      source: "Linear",
      source_ref: "LIN-4182",
      worker: %{name: "Atlas", role: "Agent"},
      updated: "2m ago",
      path: "/tasks/task-1"
    }
  end

  test "board groups tasks and keeps selected links accessible" do
    html =
      render_component(&TaskViewComponents.task_board/1,
        id: "board",
        tasks: [task("running")],
        selected_id: "task-1",
        link_mode: :href
      )

    assert html =~ "Running"
    assert html =~ "Review deployment"
    assert html =~ "aria-current=\"page\""
    assert html =~ "No matching tasks"
    refute html =~ ">Completed</h2>"
  end

  test "table renders task information and matching empty state" do
    html =
      render_component(&TaskViewComponents.task_table/1,
        id: "table",
        tasks: [task("needs_input")],
        link_mode: :href
      )

    for text <- ["Review deployment", "Needs input", "High", "LIN-4182", "Atlas", "2m ago"],
        do: assert(html =~ text)

    assert render_component(&TaskViewComponents.task_table/1, id: "empty", tasks: []) =~
             "No matching tasks"
  end
end
