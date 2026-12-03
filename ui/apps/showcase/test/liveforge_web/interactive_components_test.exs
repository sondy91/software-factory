defmodule LiveforgeUI.InteractiveComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.Component
  import Phoenix.LiveViewTest
  import LiveforgeUI.InteractiveComponents

  test "dialog and menus render caller content and accessible relationships" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.dialog id="edit-dialog">
        <:trigger>Edit</:trigger>
        <:title>Edit settings</:title>
        <p>Caller body</p>
        <:footer><button type="button" phx-click={close_dialog("edit-dialog")}>Done</button></:footer>
      </.dialog>
      <.dropdown_menu id="actions">
        <:trigger>Actions</:trigger>
        <.dropdown_menu_item phx-click="rename">Rename</.dropdown_menu_item>
        <.dropdown_menu_item disabled>Unavailable</.dropdown_menu_item>
      </.dropdown_menu>
      """)

    assert html =~ ~s(aria-labelledby="edit-dialog-title")
    assert html =~ ~s(phx-hook="PetalAlertDialog")
    assert html =~ "Caller body"
    assert html =~ "Done"
    assert html =~ ~s(phx-hook="DropdownMenu")
    assert html =~ ~s(aria-controls="actions-menu")
    assert html =~ ~s(aria-labelledby="actions-trigger")
    assert html =~ ~s(role="menuitem")
    assert html =~ "rename"
    assert html =~ "disabled"
  end

  test "popover and tooltip label their surfaces and disabled triggers" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.popover id="settings" label="Settings panel" disabled>
        <:trigger>Settings</:trigger>
        <p>Panel content</p>
      </.popover>
      <.tooltip id="help-tip" label="Extra help">
        <:trigger>Help</:trigger>
      </.tooltip>
      """)

    assert html =~ ~s(aria-label="Settings panel")
    assert html =~ ~s(popovertarget="settings")
    assert html =~ ~s(phx-hook="PetalPopover")
    assert html =~ ~s(aria-describedby="help-tip")
    assert html =~ ~s(role="tooltip")
    assert html =~ "disabled"
  end
end
