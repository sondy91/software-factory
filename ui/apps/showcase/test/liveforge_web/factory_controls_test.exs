defmodule Liveforge.FactoryControlsTest do
  use ExUnit.Case, async: false
  alias Liveforge.{Operations, ResponseDemo, ResponseState, Workbench}
  alias LiveforgeWeb.{CatalogLive, FactoryLive, WorkbenchLive}

  defp socket(connected \\ false) do
    %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}},
      transport_pid: if(connected, do: self()),
      private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }
  end

  setup do
    ResponseDemo.act("reset")
    on_exit(fn -> ResponseDemo.act("reset") end)
    :ok
  end

  test "factory and native examples render the new controls with unique IDs" do
    for {path, texts} <- [
          {"/factory", ["Operational work items", "Search sessions", "factory-sidebar-mobile"]},
          {"/storybook/examples/factory_workspace", ["Search sessions", "pc-pagination"]},
          {"/workbench", ["A few questions", "Streaming response", "questionnaire_event"]},
          {"/storybook/examples/ai_workbench", ["A few questions", "Streaming response"]}
        ] do
      conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert conn.status == 200, path
      for text <- texts, do: assert(conn.resp_body =~ text, "#{path}: #{text}")
      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids)), path
    end
  end

  test "factory table events use Petal query state without affecting task context" do
    {:ok, initial} = FactoryLive.mount(%{}, %{}, socket())

    {:noreply, page} =
      FactoryLive.handle_event("operations-table", %{"op" => "page", "page" => "2"}, initial)

    assert page.assigns.operations_table.state.page == 2

    {rows, _} =
      Operations.page(page.assigns.operations_table.rows, page.assigns.operations_table.state)

    assert length(rows) == 5
    assert page.assigns.workflow_queue == initial.assigns.workflow_queue

    {:noreply, filtered} =
      FactoryLive.handle_event(
        "operations-table",
        %{"op" => "search", "term" => "telemetry"},
        page
      )

    assert {[%{id: "op-011"}], _} =
             Operations.page(
               filtered.assigns.operations_table.rows,
               filtered.assigns.operations_table.state
             )

    assert filtered.assigns.operations_table.state.page == 1
  end

  test "questionnaire save and reset validate current identity and revision in the composed example" do
    {:ok, initial} = WorkbenchLive.mount(%{}, %{}, socket())

    params = %{
      "action" => "submit",
      "questionnaire_id" => "project-brief",
      "expected_revision" => "1",
      "answers" => %{
        "goal" => "improve",
        "priorities" => ["quality", "cost"],
        "context" => "Keep this scoped."
      }
    }

    {:noreply, completed} =
      Liveforge.Stories.AiWorkbench.handle_event("questionnaire_event", params, initial)

    assert completed.assigns.workbench_clarifications.completed
    assert completed.assigns.workbench_clarifications.revision == 2
    assert completed.assigns.workbench_prompt == initial.assigns.workbench_prompt
    {:noreply, replay} = WorkbenchLive.handle_event("questionnaire_event", params, completed)
    assert replay.assigns.workbench_clarifications == completed.assigns.workbench_clarifications

    {:noreply, reset} =
      WorkbenchLive.handle_event(
        "questionnaire_event",
        %{"action" => "reset", "questionnaire_id" => "project-brief", "expected_revision" => "2"},
        completed
      )

    assert reset.assigns.workbench_clarifications.answers == %{}
    assert reset.assigns.workbench_clarifications.revision == 3

    {:noreply, forged} =
      WorkbenchLive.handle_event(
        "questionnaire_event",
        %{params | "expected_revision" => "3", "questionnaire_id" => "foreign"},
        reset
      )

    assert forged.assigns.workbench_clarifications == reset.assigns.workbench_clarifications
  end

  test "old invalidations fetch the latest shared snapshot and connected remount recovers it" do
    {:ok, initial} = WorkbenchLive.mount(%{}, %{}, socket(true))

    {:noreply, started} =
      WorkbenchLive.handle_event(
        "response_action",
        %{"action" => "start", "text" => "forged response"},
        initial
      )

    assert started.assigns.workbench_response.state.status == "running"
    ResponseDemo.tick(ResponseDemo)
    {:ok, latest} = ResponseDemo.act("pause")
    assert latest.cursor >= 1
    {:noreply, recovered} = WorkbenchLive.handle_info({:response_updated, -999, 0}, started)
    assert recovered.assigns.workbench_response.state == latest
    refute recovered.assigns.workbench_response.state.text =~ "forged response"
    {:ok, remounted} = WorkbenchLive.mount(%{}, %{}, socket(true))
    assert remounted.assigns.workbench_response.state == latest

    {:noreply, story} =
      Liveforge.Stories.AiWorkbench.handle_info({:response_updated, -999, 0}, remounted)

    assert story.assigns.workbench_response.state == latest

    {:noreply, invalid} =
      WorkbenchLive.handle_event(
        "response_action",
        %{"action" => "replace", "state" => %{}},
        story
      )

    assert invalid.assigns.workbench_response.state == latest
  end

  test "mount subscriptions are idempotent and static gallery variants do not follow the demo" do
    {:ok, _} = WorkbenchLive.mount(%{}, %{}, socket(true))
    {:ok, _} = WorkbenchLive.mount(%{}, %{}, socket(true))
    {:ok, snapshot} = ResponseDemo.act("reset")
    epoch = snapshot.epoch
    assert_receive {:response_updated, ^epoch, 0}
    refute_receive {:response_updated, ^epoch, 0}, 10

    {:ok, catalog} = CatalogLive.mount(%{}, %{}, socket())

    {:noreply, fixture} =
      CatalogLive.handle_params(
        %{"id" => "streaming_response", "variant" => "complete"},
        "",
        catalog
      )

    assert fixture.assigns.workbench_response ==
             ResponseState.fixture("streaming_response", "complete")

    refute fixture.assigns.response_follow_demo
    {:noreply, unchanged} = CatalogLive.handle_info({:response_updated, epoch, 0}, fixture)
    assert unchanged.assigns.workbench_response == fixture.assigns.workbench_response
  end

  test "inactive gallery entries cannot act on the shared response and schema variants stay isolated" do
    {:ok, catalog} = CatalogLive.mount(%{}, %{}, socket())
    {:noreply, inactive} = CatalogLive.handle_params(%{"id" => "agent_card"}, "", catalog)
    before = ResponseDemo.snapshot()
    {:noreply, _} = CatalogLive.handle_event("response_action", %{"action" => "start"}, inactive)
    assert ResponseDemo.snapshot() == before

    {:noreply, readonly} =
      CatalogLive.handle_params(%{"id" => "questionnaire", "variant" => "readonly"}, "", catalog)

    assert readonly.assigns.workbench_clarifications.readonly
    assert readonly.assigns.workbench_prompt == Workbench.defaults().workbench_prompt
  end
end
