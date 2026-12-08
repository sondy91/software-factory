defmodule LiveforgeWeb.ChoiceDisclosureTest do
  use ExUnit.Case, async: true
  import Phoenix.Component
  import Phoenix.LiveViewTest
  import LiveforgeUI.{ChoiceComponents, DisclosureComponents}

  test "combobox preserves form value, help and server validation associations" do
    html =
      render_component(&combobox_field/1, %{
        id: "profile",
        name: "settings[profile]",
        label: "Profile",
        value: "balanced",
        options: [{"Balanced", "balanced"}],
        help: "Choose a profile",
        error: "Unavailable",
        required: true,
        rest: %{"aria-describedby" => "external-help"}
      })

    assert html =~ ~s(for="profile-input")
    assert html =~ ~s(name="settings[profile]")
    assert html =~ ~s(value="balanced" selected)
    assert html =~ ~s(data-described-by="external-help profile-help profile-validation-error")
    assert html =~ ~s(data-invalid="true")
    assert html =~ ~s(id="profile-validation-error")
    assert html =~ ~s(id="profile-error")
    ids = Regex.scan(~r/\sid="([^"]+)"/, html) |> Enum.map(&List.last/1)
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "disabled combobox disables submitted select and visible input" do
    html =
      render_component(&combobox_field/1, %{
        id: "profile",
        name: "profile",
        label: "Profile",
        options: [],
        disabled: true
      })

    assert html =~ ~r/<select[^>]*disabled/s
    assert html =~ ~r/<input[^>]*disabled/s
    assert html =~ "No results found"
  end

  test "tabs select enabled fallback and establish stable panel relationships" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.tabs id="details" label="Details" selected="blocked" on_change="select_tab">
        <:tab id="first" label="First"><p>First content</p></:tab>
        <:tab id="blocked" label="Blocked" disabled>Blocked content</:tab>
        <:tab id="last" label="Last">Last content</:tab>
      </.tabs>
      """)

    assert html =~ ~s(data-selected="first")
    assert html =~ ~s(aria-label="Details")
    assert html =~ ~s(data-on-change="select_tab")

    assert html =~
             ~s(id="details-tab-first" role="tab" aria-controls="details-panel-first" aria-selected="true" tabindex="0")

    assert html =~
             ~s(id="details-panel-blocked" role="tabpanel" aria-labelledby="details-tab-blocked" tabindex="0" hidden)
  end

  test "single accordion only renders first requested open section and groups details" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.accordion id="faq">
        <:item title="First" open>First content</:item>
        <:item title="Second" open>Second content</:item>
      </.accordion>
      """)

    assert length(Regex.scan(~r/<details[^>]*\sopen/, html)) == 1
    assert length(Regex.scan(~r/name="faq-group"/, html)) == 2
    assert html =~ "<summary"
    assert html =~ "Second content"
  end

  test "multiple accordion keeps both open; empty accordion has useful fallback" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.accordion id="faq" multiple>
        <:item title="First" open>One</:item>
        <:item title="Second" open>Two</:item>
      </.accordion>
      <.accordion id="empty" />
      """)

    assert length(Regex.scan(~r/<details[^>]*\sopen/, html)) == 2
    refute html =~ ~s(name="faq-group")
    assert html =~ "No sections available."
  end

  test "tab events accept supported selection and preserve form values" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, primitive_values: Liveforge.PrimitivesDemo.defaults()}
    }

    {:noreply, updated} =
      LiveforgeWeb.PrimitivesLive.event(socket, "primitive_tab", %{"value" => "activity"})

    assert updated.assigns.primitive_values["tab"] == "activity"
    assert updated.assigns.primitive_values["name"] == socket.assigns.primitive_values["name"]

    {:noreply, unchanged} =
      LiveforgeWeb.PrimitivesLive.event(updated, "primitive_tab", %{"value" => "invalid"})

    assert unchanged.assigns == updated.assigns
  end
end
