defmodule Liveforge.WorkflowTest do
  use ExUnit.Case, async: false
  alias Liveforge.{Workflow, Verification}
  alias LiveforgeWeb.{FactoryLive, CatalogLive}

  test "default sample correlates only the selected task's attempt and artifacts" do
    state = Workflow.defaults()
    assert state.workflow_queue.selected_id == "task-31"
    assert Enum.map(state.workflow_history.attempts, & &1.id) == ["run-142-2", "run-142-1"]
    assert state.workflow_history.selected_id == "run-142-2"

    assert Enum.all?(
             state.workflow_artifact.artifacts,
             &(&1.session_id == "sf-142" and &1.attempt == 2)
           )

    assert Verification.normalize(state.workflow_checks.data).status == :checking

    prior = Workflow.transition(state, "history_select", %{"id" => "run-142-1"})
    assert prior.workflow_history.selected_id == "run-142-1"
    assert prior.workflow_artifact.artifacts == []
    assert prior.workflow_artifact.selected_id == nil
    assert Verification.normalize(prior.workflow_checks.data).status == :blocked
  end

  test "switching tasks clears foreign attempt and artifact context" do
    state = Workflow.defaults() |> Workflow.transition("delivery_select", %{"id" => "task-30"})
    assert Enum.map(state.workflow_history.attempts, & &1.id) == ["run-143-1"]
    assert state.workflow_history.selected_id == "run-143-1"
    assert state.workflow_artifact.artifacts == []
    assert state.workflow_artifact.selected_id == nil
    assert Verification.normalize(state.workflow_checks.data).status == :incomplete

    # A preparation failure has no invented test failure or successful verification.
    failed = Workflow.transition(state, "delivery_select", %{"id" => "task-29"})
    assert failed.workflow_checks.data.checks == []
    assert failed.workflow_scope_label =~ "sf-144"
    assert failed.workflow_history.selected_id == "run-144-1"
  end

  test "forged cross-session selections and malformed events preserve valid state" do
    state = Workflow.defaults()

    for {event, params} <- [
          {"history_select", %{"id" => "run-145-1"}},
          {"artifact_select", %{"id" => "../../secret"}},
          {"delivery_select", %{"id" => String.duplicate("x", 1000)}},
          {"delivery_select", %{"id" => %{}}},
          {"delivery_filter", nil},
          {"unknown", %{}}
        ] do
      assert Workflow.transition(state, event, params) == state
    end

    selected = Workflow.transition(state, "artifact_select", %{"id" => "patch-142"})
    assert selected.workflow_artifact.selected_id == "patch-142"
    assert selected.workflow_history == state.workflow_history
  end

  test "factory and native Storybook use the same isolated workflow handlers" do
    {:ok, socket} =
      FactoryLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}})

    {:noreply, selected} =
      FactoryLive.handle_event("delivery_select", %{"id" => "task-28"}, socket)

    assert selected.assigns.workflow_history.selected_id == "run-145-1"
    assert Verification.normalize(selected.assigns.workflow_checks.data).status == :passed

    {:noreply, story} =
      Liveforge.Stories.FactoryWorkspace.handle_event(
        "delivery_select",
        %{"id" => "task-28"},
        socket
      )

    assert Map.take(story.assigns, Workflow.keys()) == Map.take(selected.assigns, Workflow.keys())

    {:ok, fresh} =
      FactoryLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}})

    assert fresh.assigns.workflow_queue.selected_id == "task-31"
  end

  test "gallery variants and handlers stay local and render selected artifacts safely" do
    {:ok, socket} =
      CatalogLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}},
        private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}}
      })

    {:noreply, socket} = CatalogLive.handle_params(%{"id" => "artifact_browser"}, "", socket)

    {:noreply, socket} =
      CatalogLive.handle_event("artifact_select", %{"id" => "patch-142"}, socket)

    html =
      CatalogLive.render(socket.assigns) |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

    assert html =~ "auth-refresh.patch"
    assert html =~ "diff --git"

    {:noreply, empty} =
      CatalogLive.handle_params(%{"id" => "artifact_browser", "variant" => "empty"}, "", socket)

    assert empty.assigns.workflow_artifact.artifacts == []
    {:noreply, queue} = CatalogLive.handle_params(%{"id" => "task_queue"}, "", socket)

    {:noreply, filtered} =
      CatalogLive.handle_event(
        "delivery_filter",
        %{"query" => "regression", "status" => "queued"},
        queue
      )

    assert filtered.assigns.workflow_queue.query == "regression"
    assert filtered.assigns.workflow_queue.status == "queued"
  end
end
