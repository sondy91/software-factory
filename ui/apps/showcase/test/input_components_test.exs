defmodule LiveforgeUI.InputComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias LiveforgeUI.InputComponents, as: Inputs

  test "text fields merge descriptions and preserve native attributes" do
    html =
      render_component(&Inputs.input_field/1, %{
        id: "email",
        name: "email",
        label: "Email",
        type: "email",
        help: "Help",
        error: "Error",
        label_hidden: true,
        rest: %{"aria-describedby": "extra", placeholder: "Address"}
      })

    assert html =~ ~s(for="email")
    assert html =~ ~s(aria-describedby="extra email-help email-error")
    assert html =~ ~s(aria-invalid="true")
    assert html =~ ~s(placeholder="Address")
    assert html =~ "input-field__label--hidden"
  end

  test "textarea preserves a leading newline and escapes its value" do
    html =
      render_component(&Inputs.textarea_field/1, %{
        id: "notes",
        name: "notes",
        label: "Notes",
        value: "\n<hello>"
      })

    assert html =~ "\n\n&lt;hello&gt;</textarea>"
  end

  test "select and radio reflect the selected value" do
    assigns = %{
      id: "color",
      name: "color",
      label: "Color",
      value: "2",
      options: [{"Red", 1}, {"Blue", 2}],
      help: "Choose one",
      error: "Required"
    }

    select = render_component(&Inputs.select_field/1, assigns)
    radio = render_component(&Inputs.radio_group/1, assigns)
    assert select =~ ~r/<option[^>]*value="2"[^>]*selected/
    assert radio =~ ~r/<input[^>]*value="2"[^>]*checked/
    assert radio =~ "<fieldset"
    assert radio =~ "<legend"
    assert radio =~ ~s(aria-describedby="color-help color-error")
  end

  test "boolean controls submit false when unchecked and do not submit while disabled" do
    for component <- [&Inputs.checkbox_field/1, &Inputs.switch_field/1] do
      html =
        render_component(component, %{
          id: "enabled",
          name: "enabled",
          label: "Enabled",
          checked: true,
          disabled: true
        })

      assert html =~ ~r/<input[^>]*type="hidden"[^>]*value="false"[^>]*disabled/
      assert html =~ ~r/type="checkbox"[^>]*checked[^>]*disabled/
    end

    assert render_component(&Inputs.switch_field/1, %{id: "s", name: "s", label: "Switch"}) =~
             ~s(role="switch")
  end
end
