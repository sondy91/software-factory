defmodule LiveforgeWeb.SettingsTest do
  use ExUnit.Case, async: true
  alias LiveforgeWeb.SettingsLive

  defp socket do
    {:ok, socket} =
      SettingsLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}})

    socket
  end

  test "changes are validated and saved only when valid" do
    initial = socket()

    params = %{
      "workspace_name" => "  Studio  ",
      "timezone" => "UTC",
      "email_updates" => "true",
      "run_alerts" => "false",
      "concurrency" => "4",
      "merge_approval" => "true"
    }

    {:noreply, changed} =
      SettingsLive.handle_event("settings_change", %{"settings" => params}, initial)

    assert changed.assigns.values["workspace_name"] == "Studio"
    assert changed.assigns.values != changed.assigns.saved

    {:noreply, saved} =
      SettingsLive.handle_event("settings_save", %{"settings" => params}, changed)

    assert saved.assigns.values == saved.assigns.saved
    assert saved.assigns.notice =~ "preview session"

    invalid = %{params | "workspace_name" => " ", "timezone" => "invalid", "concurrency" => "12"}

    {:noreply, rejected} =
      SettingsLive.handle_event("settings_save", %{"settings" => invalid}, saved)

    assert rejected.assigns.saved == saved.assigns.saved
    assert Map.has_key?(rejected.assigns.errors, "workspace_name")
    assert Map.has_key?(rejected.assigns.errors, "timezone")
    assert Map.has_key?(rejected.assigns.errors, "concurrency")
  end

  test "discard restores the last saved values" do
    initial = socket()

    {:noreply, changed} =
      SettingsLive.handle_event(
        "settings_change",
        %{"settings" => %{"workspace_name" => "Another", "timezone" => "UTC"}},
        initial
      )

    {:noreply, reset} = SettingsLive.handle_event("settings_reset", %{}, changed)
    assert reset.assigns.values == initial.assigns.saved
    assert reset.assigns.errors == %{}
  end
end
