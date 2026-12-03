defmodule LiveforgeUI.ControlPrimitivesTest do
  use ExUnit.Case, async: true
  import Phoenix.Component
  import Phoenix.LiveViewTest
  import LiveforgeUI.ControlPrimitives
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  alias Phoenix.LiveView.JS

  test "confirmation delegates named modal semantics and caller actions to Petal" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.alert_dialog id="confirm" title="Apply profile?" description="This affects the preview only." on_confirm={JS.push("confirm_profile")} on_cancel={JS.push("cancel_profile")}>
        <:trigger>Review profile</:trigger><p>Balanced profile</p>
      </.alert_dialog>
      """)

    assert html =~ ~s(role="alertdialog")
    assert html =~ ~s(aria-controls="confirm")
    assert html =~ ~s(aria-haspopup="dialog")
    assert html =~ ~s(aria-describedby="confirm-description")
    assert html =~ "data-pc-alert-dialog-cancel"
    assert html =~ "data-pc-alert-dialog-confirm"
    assert html =~ "confirm_profile"
    assert html =~ "cancel_profile"
    assert html =~ "Balanced profile"
    assert html =~ ~s(phx-hook="PetalAlertDialog")
    refute html =~ "PetalAlertDialogTrigger"
    refute html =~ ~s(phx-update="ignore")
  end

  test "destructive confirmation is explicit and trigger disabled state is local" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.alert_dialog id="discard" title="Discard draft?" description="Remove this preview draft." variant="destructive" trigger_disabled>
        <:trigger>Review discard</:trigger>
      </.alert_dialog>
      """)

    assert html =~ "pc-alert-dialog--destructive"
    assert html =~ ~r/<button[^>]*disabled/s
    assert html =~ ~s(aria-labelledby="discard-title")
    refute html =~ ~r/<dialog[^>]*\sopen(?:\s|>)/s
  end

  test "button group names existing actions and preserves types and disabled items" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.button_group id="actions" label="Preview actions" orientation="vertical">
        <.shared_button type="submit">Save</.shared_button><.shared_button disabled>Unavailable</.shared_button>
      </.button_group>
      """)

    assert html =~ ~s(role="group" aria-label="Preview actions")
    assert html =~ "foundation-button-group--vertical"
    assert html =~ ~s(type="submit")
    assert html =~ "disabled"
    refute html =~ ~s(role="toolbar")
  end

  test "input group composes input help error and affix associations without changing submitted value" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.input_group id="branch" name="settings[branch]" label="Branch" value="feat/refresh" prefix="refs/heads/" suffix="branch" help="Choose a branch" error="Review the name" aria-describedby="outside">
        <:actions><.shared_button type="submit">Inspect</.shared_button></:actions>
      </.input_group>
      """)

    assert html =~ ~s(name="settings[branch]" type="text" value="feat/refresh")
    assert html =~ ~s(aria-describedby="outside branch-affixes branch-help branch-error")
    assert html =~ ~s(aria-invalid="true")
    assert html =~ ~s(for="branch")
    assert html =~ ~s(id="branch-affixes")
    assert html =~ "input-field__frame--adorned"
    assert html =~ "Inspect"
    ids = Regex.scan(~r/\sid="([^"]+)"/, html) |> Enum.map(&List.last/1)
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "disabled input group uses native fieldset inheritance for slotted actions" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.input_group id="disabled" name="branch" label="Branch" disabled>
        <:actions><button type="submit">Inspect</button></:actions>
      </.input_group>
      """)

    assert html =~ ~r/<fieldset[^>]*disabled/s
    assert html =~ ~r/<input[^>]*disabled/s
    assert html =~ ~s(type="submit")
  end

  test "readonly input groups keep descriptions and action controls" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.input_group id="readonly" name="branch" label="Branch" value="feat/review" readonly aria-invalid="true">
        <:actions><button type="submit">Inspect</button></:actions>
      </.input_group>
      """)

    assert html =~ ~r/<input[^>]*readonly/s
    assert html =~ ~s(aria-invalid="true")
    refute html =~ ~r/<fieldset[^>]*disabled/s
    assert html =~ "Inspect"
  end

  test "input and affix text stay escaped" do
    html =
      render_component(&input_group/1, %{
        id: "unsafe",
        name: "value",
        label: "Value",
        prefix: "<script>unsafe</script>",
        value: "\"quoted\""
      })

    assert html =~ "&lt;script&gt;unsafe&lt;/script&gt;"
    refute html =~ "<script>"
    assert html =~ ~s(value="&quot;quoted&quot;")
  end

  test "slider clamps and rounds onto the step grid anchored at min" do
    for {value, expected} <- [{-100, 2}, {2, 2}, {39, 38}, {41, 44}, {100, 98}, {999, 98}] do
      html =
        render_component(&slider/1, %{
          id: "range",
          name: "limit",
          label: "Worker limit",
          min: 2,
          max: 100,
          step: 6,
          value: value
        })

      assert html =~ ~s(value="#{expected}")
      assert html =~ ~s(min="2" max="100" step="6")
      assert html =~ ~s(type="range")
    end
  end

  test "slider connects label help errors and existing caller descriptions" do
    html =
      render_component(&slider/1, %{
        id: "workers",
        name: "settings[workers]",
        label: "Concurrent tasks",
        value: 4,
        min: 1,
        max: 8,
        help: "Up to eight",
        error: "Review limit",
        disabled: true,
        rest: %{"aria-describedby" => "external"}
      })

    assert html =~ ~s(for="workers")
    assert html =~ ~s(aria-describedby="external workers-help workers-error")
    assert html =~ ~s(aria-invalid="true")
    assert html =~ ~s(disabled)
    assert html =~ ~s(phx-hook="RangeInput")
    refute html =~ ~s(role="slider")
    refute html =~ ~s(phx-update="ignore")
  end

  test "slider rejects impossible bounds" do
    for attrs <- [%{min: 5, max: 5}, %{min: 6, max: 5}, %{step: 0}, %{step: -1}] do
      assert_raise ArgumentError, fn ->
        render_component(
          &slider/1,
          Map.merge(%{id: "range", name: "limit", label: "Limit"}, attrs)
        )
      end
    end
  end

  test "confirmation and action demo events accept only the supported intents" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        primitive_values: Liveforge.PrimitivesDemo.defaults(),
        primitive_notice: nil
      }
    }

    {:noreply, confirmed} =
      LiveforgeWeb.PrimitivesLive.event(socket, "primitive_confirm", %{"decision" => "confirm"})

    assert confirmed.assigns.primitive_notice == "Preview setting confirmed."

    {:noreply, cancelled} =
      LiveforgeWeb.PrimitivesLive.event(socket, "primitive_confirm", %{"decision" => "cancel"})

    assert cancelled.assigns.primitive_notice == "Preview setting cancelled."

    for {event, params} <- [
          {"primitive_confirm", %{"decision" => "publish"}},
          {"primitive_action", %{"action" => "execute"}}
        ] do
      {:noreply, unchanged} = LiveforgeWeb.PrimitivesLive.event(socket, event, params)
      assert unchanged.assigns == socket.assigns
    end
  end

  test "slider and grouped input events preserve sibling state and validate range values" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        primitive_values: Liveforge.PrimitivesDemo.defaults(),
        primitive_notice: nil
      }
    }

    {:noreply, changed} =
      LiveforgeWeb.PrimitivesLive.event(socket, "primitive_change", %{
        "primitives" => %{"parallelism" => "8", "branch" => "feat/refresh"}
      })

    assert changed.assigns.primitive_values["parallelism"] == "8"
    assert changed.assigns.primitive_values["name"] == socket.assigns.primitive_values["name"]

    {:noreply, submitted} =
      LiveforgeWeb.PrimitivesLive.event(changed, "primitive_group_submit", %{
        "primitives" => %{"branch" => "feat/review"}
      })

    assert submitted.assigns.primitive_values["parallelism"] == "8"
    assert submitted.assigns.primitive_notice == "Branch preview inspected: feat/review"
    assert Liveforge.PrimitivesDemo.normalize(%{"parallelism" => "999"})["parallelism"] == "4"
  end

  test "existing profile confirmation and settings consumers keep shared controls and original contracts" do
    for {path, markers} <- [
          {"/gallery/foundation_controls",
           ["foundation-alert-dialog", "foundation_confirm", "foundation_cancel"]},
          {"/gallery/advanced_forms",
           ["foundation-button-group", "navigation_save", "navigation_reset", "settings[model]"]},
          {"/sessions/sf-142", ["Session controls"]}
        ] do
      conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert conn.status == 200
      for marker <- markers, do: assert(conn.resp_body =~ marker)
    end
  end
end
