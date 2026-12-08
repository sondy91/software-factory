defmodule Liveforge.InteractionsTest do
  use ExUnit.Case, async: false
  alias LiveforgeWeb.{CatalogLive, WorkbenchLive}

  defp socket do
    %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}},
      private: %{live_temp: %{}, lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }
  end

  test "standalone and composed controls render named panels, linked separators and unique IDs" do
    for path <- [
          "/workbench",
          "/gallery/ai_workbench",
          "/storybook/examples/ai_workbench",
          "/gallery/overlay_primitives",
          "/gallery/resizable_workspace"
        ] do
      conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert conn.status == 200, path
      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids)), path

      if path != "/gallery/resizable_workspace" do
        assert conn.resp_body =~ ~s(popover="auto" role="dialog" aria-labelledby=)
        assert conn.resp_body =~ ~s(phx-hook="PetalContextMenu")
        assert conn.resp_body =~ ~s(phx-hook="PetalPopover")
      end

      if path != "/gallery/overlay_primitives" do
        assert conn.resp_body =~ ~s(phx-hook="PetalResizable")
        assert conn.resp_body =~ ~s(aria-label="Resize implementation and run output")
        assert conn.resp_body =~ "resize-workspace-group"
      end
    end
  end

  test "composed pin actions reject stale revisions and do not touch sample conversation" do
    {:ok, initial} = WorkbenchLive.mount(%{}, %{}, socket())

    params = %{
      "action" => "pin",
      "session_id" => "sf-142",
      "expected_revision" => "0",
      "context_token" => initial.assigns.workspace_context_token
    }

    {:noreply, pinned} =
      Liveforge.Stories.AiWorkbench.handle_event("overlay_event", params, initial)

    assert pinned.assigns.workbench_overlays.pinned
    assert pinned.assigns.workbench_overlays.revision == 1
    assert pinned.assigns.workbench_turns == initial.assigns.workbench_turns
    {:noreply, replay} = WorkbenchLive.handle_event("overlay_event", params, pinned)
    assert replay.assigns.workbench_overlays == pinned.assigns.workbench_overlays
  end

  test "gallery readonly controls reject crafted action events" do
    {:ok, mounted} = CatalogLive.mount(%{}, %{}, socket())

    {:noreply, selected} =
      CatalogLive.handle_params(
        %{"id" => "overlay_primitives", "variant" => "readonly"},
        "",
        mounted
      )

    {:noreply, same} =
      CatalogLive.handle_event(
        "overlay_event",
        %{"action" => "pin", "session_id" => "sf-142", "expected_revision" => "0"},
        selected
      )

    assert same.assigns.workbench_overlays == selected.assigns.workbench_overlays
  end

  test "resize receipts validate percentages without sending live sizes back into markup" do
    {:ok, mounted} = CatalogLive.mount(%{}, %{}, socket())

    {:noreply, selected} =
      CatalogLive.handle_params(%{"id" => "resizable_workspace"}, "", mounted)

    {:noreply, resized} =
      CatalogLive.handle_event(
        "workspace_resize",
        %{
          "sizes" => [35, 65],
          "id" => selected.assigns.workspace_group_id,
          "context_token" => selected.assigns.workspace_context_token
        },
        selected
      )

    assert resized.assigns.workspace_state.sizes == [35, 65]
    assert resized.assigns.workbench_workspace == selected.assigns.workbench_workspace

    for sizes <- [[0, 100], [50, 60], ["50", "50"], [50, 50, 0], %{}] do
      {:noreply, same} =
        CatalogLive.handle_event(
          "workspace_resize",
          %{
            "sizes" => sizes,
            "id" => resized.assigns.workspace_group_id,
            "context_token" => resized.assigns.workspace_context_token
          },
          resized
        )

      assert same.assigns.workspace_state == resized.assigns.workspace_state
    end

    {:noreply, other} = CatalogLive.handle_params(%{"id" => "agent_card"}, "", resized)
    {:noreply, same} = CatalogLive.handle_event("workspace_resize", %{"sizes" => [35, 65]}, other)
    assert same.assigns.workspace_state == other.assigns.workspace_state
  end

  test "reset targets and resize commits require the active host generation" do
    {:ok, workbench} = WorkbenchLive.mount(%{}, %{}, socket())

    params = %{
      "id" => "workbench-split-group",
      "context_token" => workbench.assigns.workspace_context_token
    }

    {:noreply, reset} = WorkbenchLive.handle_event("workspace_reset", params, workbench)

    assert reset.private.live_temp[:push_events] == [
             [
               "workspace:reset",
               %{
                 id: "workbench-split-group",
                 context_token: workbench.assigns.workspace_context_token
               }
             ]
           ]

    {:noreply, ignored} =
      WorkbenchLive.handle_event("workspace_reset", Map.put(params, "id", "forged"), workbench)

    refute Map.has_key?(ignored.private.live_temp, :push_events)
    {:ok, mounted} = CatalogLive.mount(%{}, %{}, socket())

    {:noreply, selected} =
      CatalogLive.handle_params(%{"id" => "resizable_workspace"}, "", mounted)

    params = %{
      "id" => "specimen-split-group",
      "context_token" => selected.assigns.workspace_context_token,
      "sizes" => [35, 65]
    }

    {:noreply, replacement} =
      CatalogLive.handle_params(
        %{"id" => "resizable_workspace", "variant" => "vertical"},
        "",
        selected
      )

    {:noreply, ignored} = CatalogLive.handle_event("workspace_resize", params, replacement)
    assert ignored.assigns.workspace_state == replacement.assigns.workspace_state
    {:noreply, ignored} = CatalogLive.handle_event("workspace_reset", params, replacement)
    refute Map.has_key?(ignored.private.live_temp, :push_events)
  end

  test "delayed menu actions cannot mutate an inactive or replacement specimen" do
    {:ok, mounted} = CatalogLive.mount(%{}, %{}, socket())
    {:noreply, first} = CatalogLive.handle_params(%{"id" => "overlay_primitives"}, "", mounted)

    params = %{
      "action" => "pin",
      "session_id" => "sf-142",
      "expected_revision" => "0",
      "context_token" => first.assigns.workspace_context_token
    }

    {:noreply, away} = CatalogLive.handle_params(%{"id" => "test_results"}, "", first)
    {:noreply, same} = CatalogLive.handle_event("overlay_event", params, away)
    assert same.assigns.workbench_overlays == away.assigns.workbench_overlays
    {:noreply, replacement} = CatalogLive.handle_params(%{"id" => "overlay_primitives"}, "", away)
    {:noreply, same} = CatalogLive.handle_event("overlay_event", params, replacement)
    refute same.assigns.workbench_overlays.pinned

    {:noreply, valid} =
      CatalogLive.handle_event(
        "overlay_event",
        Map.put(params, "context_token", replacement.assigns.workspace_context_token),
        replacement
      )

    assert valid.assigns.workbench_overlays.pinned
  end
end
