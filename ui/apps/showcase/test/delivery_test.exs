defmodule Liveforge.DeliveryTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Delivery
  alias LiveforgeWeb.DeliveryComponents

  test "queue filters and renders fixed session links and selection" do
    attrs = Delivery.attributes("task_queue", "filtered")
    html = render_component(&DeliveryComponents.task_queue/1, Map.put(attrs, :id, "queue"))
    assert html =~ "Add regression coverage"
    refute html =~ "Refresh authentication token"
    assert html =~ ~s(href="/sessions/sf-143")
    assert html =~ "delivery_filter"
    assert html =~ "delivery_select"
    assert html =~ ~s(aria-pressed="true")

    assert render_component(&DeliveryComponents.task_queue/1, %{id: "q", tasks: []}) =~
             "No tasks reported"

    assert render_component(&DeliveryComponents.task_queue/1, %{
             id: "q",
             tasks: attrs.tasks,
             query: "nothing"
           }) =~ "No tasks match"
  end

  test "history renders outcomes, metadata, native summaries and empty state" do
    attrs = Delivery.attributes("run_history", "failed")
    html = render_component(&DeliveryComponents.run_history/1, Map.put(attrs, :id, "history"))
    assert html =~ "failed"
    assert html =~ "6m 22s"
    assert html =~ "b2d46ac"
    assert html =~ "<details>"
    assert html =~ "history_select"

    assert render_component(&DeliveryComponents.run_history/1, %{id: "h"}) =~
             "No attempts reported"
  end

  test "normalization bounds data, preserves IDs without truncation and rejects unsafe paths" do
    entries = [
      %{id: "safe", title: "<script>", session_id: "../bad"},
      %{id: "safe", title: "duplicate"},
      %{id: String.duplicate("a", 81)},
      %{id: <<255>>},
      nil
    ]

    assert [%{id: "safe", session_id: nil}] = Delivery.tasks(entries)
    html = render_component(&DeliveryComponents.task_queue/1, %{id: "q", tasks: entries})
    assert html =~ "&lt;script&gt;"
    refute html =~ "href="
    assert length(Delivery.tasks(for n <- 1..100, do: %{id: "t#{n}"})) == 50
    assert hd(Delivery.tasks([%{id: "x", title: <<255>>}])).title == "Untitled task"

    assert hd(Delivery.tasks([%{id: "x", title: "a" <> String.duplicate("\u0301", 1001)}])).title ==
             "Untitled task"
  end

  test "demo transitions validate selections and filters" do
    state = Delivery.attributes("task_queue", "default")

    assert %{query: "verify", status: "running", selected_id: "task-31"} =
             Delivery.queue_event(state, %{
               "action" => "filter",
               "query" => "verify",
               "status" => "running"
             })

    assert %{selected_id: "task-31"} =
             Delivery.queue_event(state, %{"action" => "select", "id" => "../bad"})

    attempts = Delivery.attributes("run_history", "default").attempts

    assert Delivery.history_event(attempts, %{"action" => "select", "id" => "run-142-2"}) ==
             "run-142-2"

    assert Delivery.history_event(attempts, %{"action" => "select", "id" => "bad"}, "run-142-2") ==
             "run-142-2"
  end

  test "accepted strings and selections detach from large backing binaries" do
    large = :binary.copy("a", 20_000_000)
    borrowed = :binary.part(large, 0, 80)
    assert :binary.referenced_byte_size(borrowed) == 20_000_000

    [task] =
      Delivery.tasks([
        %{id: borrowed, title: borrowed, owner: borrowed, session_id: borrowed, status: "queued"}
      ])

    [attempt] =
      Delivery.attempts([
        %{
          id: borrowed,
          title: borrowed,
          commit: borrowed,
          summary: borrowed,
          session_id: borrowed
        }
      ])

    for value <- [
          task.id,
          task.title,
          task.owner,
          task.session_id,
          attempt.id,
          attempt.title,
          attempt.commit,
          attempt.summary,
          attempt.session_id,
          Delivery.query(borrowed)
        ] do
      assert :binary.referenced_byte_size(value) == byte_size(value)
    end

    selected = Delivery.selected_id([%{id: borrowed}], borrowed)
    assert :binary.referenced_byte_size(selected) == 80

    assert :binary.referenced_byte_size(
             Delivery.queue_event(%{tasks: [task]}, %{"action" => "select", "id" => borrowed}).selected_id
           ) == 80

    assert :binary.referenced_byte_size(
             Delivery.history_event([attempt], %{"action" => "select", "id" => borrowed})
           ) == 80
  end
end
