defmodule LiveforgeWeb.NavigationTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Navigation
  alias LiveforgeWeb.NavigationComponents

  test "navigation resolves only enabled known destinations" do
    assert Navigation.path("console") == "/"
    assert Navigation.path("sessions") == "/sessions"
    assert Navigation.path("future") == nil
    assert Navigation.path("https://example.com") == nil
  end

  test "settings reject disabled, unknown and incompatible choices" do
    {_, errors} = Navigation.validate(Map.merge(Navigation.defaults(), %{"model" => "horizon"}))
    assert errors["model"]

    {_, errors} =
      Navigation.validate(
        Map.merge(Navigation.defaults(), %{"model" => "scribe", "concurrency" => "9"})
      )

    assert errors["reasoning"] && errors["tools"] && errors["concurrency"]

    {_, errors} =
      Navigation.validate(
        Map.merge(Navigation.defaults(), %{
          "model" => "scribe",
          "reasoning" => "off",
          "tools" => "disabled"
        })
      )

    assert errors == %{}
    {_, errors} = Navigation.validate(%{"model" => "<script>", "concurrency" => "2x"})
    assert errors["model"] && errors["concurrency"]
  end

  test "fixtures render Petal controls, readonly, invalid, and no pages" do
    settings =
      render_component(
        &NavigationComponents.advanced_forms/1,
        NavigationComponents.attributes("advanced_forms", "invalid")
      )

    assert settings =~ "PetalComboBox"
    assert settings =~ "Enter a whole number from 1 to 8"
    assert settings =~ ~s(aria-describedby="navigation-settings-concurrency-error")
    assert settings =~ ~s(aria-invalid="true")

    readonly =
      render_component(
        &NavigationComponents.advanced_forms/1,
        NavigationComponents.attributes("advanced_forms", "readonly")
      )

    assert readonly =~ "read-only"

    palette =
      render_component(
        &NavigationComponents.command_palette/1,
        NavigationComponents.attributes("command_palette", "empty")
      )

    assert palette =~ "PetalCommand"
    assert palette =~ "No pages are available"
  end

  test "dialog has an accessible name on the native element" do
    dialog =
      render_component(
        &NavigationComponents.command_palette/1,
        NavigationComponents.attributes("command_palette", "dialog")
      )

    assert dialog =~ ~r/<dialog[^>]*aria-label="Search pages"/
    assert dialog =~ "PetalCommandDialog"
  end

  test "read-only events cannot change settings" do
    socket = %Phoenix.LiveView.Socket{assigns: %{navigation_readonly: true}}

    assert {:noreply, ^socket} =
             NavigationComponents.handle_demo_event(
               "navigation_save",
               %{"settings" => Navigation.defaults()},
               socket
             )

    assert {:noreply, ^socket} =
             NavigationComponents.handle_demo_event("navigation_reset", %{}, socket)
  end

  test "malformed and oversized settings are rejected" do
    {values, errors} =
      Navigation.validate(%{"model" => String.duplicate("é", 201), "concurrency" => ["2"]})

    assert values["model"] == ""
    assert errors["model"] && errors["concurrency"]
    {_, errors} = Navigation.validate(["invalid"])
    assert errors["model"] && errors["concurrency"]
    {_, errors} = Navigation.validate(%{"model" => <<255>>})
    assert errors["model"]
  end
end
