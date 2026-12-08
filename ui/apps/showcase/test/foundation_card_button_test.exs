defmodule LiveforgeWeb.FoundationCardButtonTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias LiveforgeUI.{BrandComponents, CardComponents}

  defp slot(content), do: [%{inner_block: fn _, _ -> content end}]

  test "card renders labelled title, selectable heading, and composable sections" do
    html =
      render_component(&CardComponents.card/1, %{
        id: "details",
        title: "Details <safe>",
        description: "More context",
        heading_level: 3,
        padding: "sm",
        class: "custom-card",
        header: slot("Actions"),
        inner_block: slot("Content"),
        footer: slot("Footer")
      })

    assert html =~ ~s(aria-labelledby="details-title")
    assert html =~ ~s(<h3 id="details-title")
    assert html =~ "Details &lt;safe&gt;"
    assert html =~ "foundation-card--sm"
    assert html =~ "custom-card"
    assert html =~ "Actions"
    assert html =~ "Content"
    assert html =~ "Footer"
  end

  test "untitled cards omit generated labelling" do
    html = render_component(&CardComponents.card/1, %{id: "plain", inner_block: slot("Content")})
    refute html =~ "aria-labelledby"
    refute html =~ "<header"
  end

  test "button passes classes and events through and names icon-only controls" do
    html =
      render_component(&BrandComponents.shared_button/1, %{
        icon_only: true,
        label: "Open settings",
        class: "custom-button",
        rest: %{"phx-click": "open"},
        inner_block: slot("⚙")
      })

    assert html =~ ~s(aria-label="Open settings")
    assert html =~ ~s(phx-click="open")
    assert html =~ "custom-button"
    assert html =~ "pc-button--icon"

    assert_raise ArgumentError, ~r/require a non-empty label/, fn ->
      render_component(&BrandComponents.shared_button/1, %{
        icon_only: true,
        inner_block: slot("⚙")
      })
    end
  end
end
