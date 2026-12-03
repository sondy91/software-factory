defmodule Liveforge.FactoryTest do
  use ExUnit.Case, async: false
  alias LiveforgeWeb.FactoryLive
  alias Liveforge.{Monitoring, Navigation}

  defp socket do
    {:ok, socket} =
      FactoryLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}})

    socket
  end

  test "factory route and composed Storybook render all ten integrated components with unique IDs" do
    for path <- ["/factory", "/storybook/examples/factory_workspace"] do
      response = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert response.status == 200

      for text <- [
            "Task queue",
            "Run history",
            "Generated artifacts",
            "Verification checks",
            "Subagent activity",
            "Context window",
            "Search pages",
            "Execution settings",
            "Notifications",
            "Monitoring overview",
            "PetalToast",
            "PetalComboBox"
          ] do
        assert response.resp_body =~ text, "#{path}: #{text}"
      end

      ids = Regex.scan(~r/\sid="([^"]+)"/, response.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids)), path
    end
  end

  test "sample snapshot changes are bounded, replace one notification ID, and emit a Petal toast" do
    original = socket()

    final =
      Enum.reduce(1..25, original, fn _, state ->
        {:noreply, next} = FactoryLive.handle_event("factory_advance", %{}, state)
        next
      end)

    assert final.assigns.factory_attention
    assert Enum.count(final.assigns.notification_entries, &(&1.id == "factory-snapshot")) == 1
    assert length(final.assigns.notification_entries) <= 20
    assert final.assigns.navigation_values == original.assigns.navigation_values

    assert ["petal:toast", %{id: "factory-snapshot", kind: :danger} = _payload] =
             Phoenix.LiveView.Utils.get_push_events(final) |> List.last()
  end

  test "settings save only valid capability combinations and retain prior saved values on error" do
    initial = socket()

    values =
      Map.merge(Navigation.defaults(), %{
        "model" => "scribe",
        "tools" => "disabled",
        "reasoning" => "off",
        "concurrency" => "3"
      })

    {:noreply, saved} =
      FactoryLive.handle_event("navigation_save", %{"settings" => values}, initial)

    assert saved.assigns.navigation_saved == values

    {:noreply, invalid} =
      FactoryLive.handle_event(
        "navigation_save",
        %{"settings" => %{values | "concurrency" => "0"}},
        saved
      )

    assert invalid.assigns.navigation_errors["concurrency"]
    assert invalid.assigns.navigation_saved == values
    assert saved.assigns.navigation_notice =~ "saved locally"
  end

  test "notification filtering and lookup ignore invalid filters and forged destinations" do
    initial = socket()

    {:noreply, unread} =
      FactoryLive.handle_event(
        "notification_action",
        %{"action" => "filter", "filter" => "unread"},
        initial
      )

    assert unread.assigns.notification_filter == "unread"

    {:noreply, unchanged} =
      FactoryLive.handle_event(
        "notification_action",
        %{"action" => "filter", "filter" => "arbitrary"},
        unread
      )

    assert unchanged.assigns == unread.assigns

    {:noreply, no_toast} =
      FactoryLive.handle_event(
        "notification_action",
        %{"action" => "toast", "id" => "missing"},
        initial
      )

    assert Phoenix.LiveView.Utils.get_push_events(no_toast) == []

    {:noreply, read} =
      FactoryLive.handle_event("notification_action", %{"action" => "mark_all"}, initial)

    assert Monitoring.unread(read.assigns.notification_entries) == 0

    assert {_, nil} =
             Monitoring.transition(initial.assigns.notification_entries, %{
               "action" => "open",
               "id" => "https://example.com",
               "destination" => "https://example.com"
             })
  end
end
