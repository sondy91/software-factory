defmodule Liveforge.SessionComponentsTest do
  use ExUnit.Case, async: false
  alias LiveforgeWeb.CatalogLive
  alias Liveforge.SessionFixtures
  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  test "timeline selection correlates the inspector with immutable emitted events" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, selected_event: SessionFixtures.event("evt-003")}
    }

    {:noreply, selected} =
      CatalogLive.handle_event("select_event", %{"event-id" => "evt-002"}, socket)

    assert selected.assigns.selected_event.exit_code == 0

    {:noreply, story_selected} =
      Liveforge.Stories.SessionWorkspace.handle_event(
        "select_event",
        %{"event-id" => "evt-002"},
        socket
      )

    assert story_selected.assigns.selected_event == selected.assigns.selected_event
    assert selected.assigns.selected_event.input.command =~ "rg token_expired"

    {:noreply, ignored} =
      CatalogLive.handle_event("select_event", %{"event-id" => "unknown"}, selected)

    assert ignored.assigns.selected_event == selected.assigns.selected_event
  end

  test "composed session exposes failure output and input without executing tools" do
    conn = response("/gallery/session_workspace")
    assert conn.status == 200
    assert conn.resp_body =~ "evt-003"
    assert conn.resp_body =~ "Assertion failed"
    assert conn.resp_body =~ "event-id"
  end

  test "native Storybook mounts and exposes all implemented component and composition stories" do
    assert length(LiveforgeWeb.Storybook.leaves()) == 134

    for entry <- Liveforge.Catalog.entries(), entry["preview"] do
      conn = response(entry["storybook_path"])
      assert conn.status == 200, entry["storybook_path"]
      refute conn.resp_body =~ "An error has occurred", entry["storybook_path"]
      assert conn.resp_body =~ "storybook.css"
    end
  end

  test "storybook assets are isolated and license-ambiguous fonts are excluded" do
    css = File.read!("priv/static/assets/storybook.css")
    assert css =~ "@scope (.liveforge-story)"
    refute File.dir?("vendor/phoenix_storybook/priv/static/fonts")
    assert File.read!("priv/static/assets/storybook.js") =~ "window.storybook"
    refute File.read!("priv/static/assets/storybook.js") =~ "new LiveSocket"
  end
end
