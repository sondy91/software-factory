defmodule LiveforgeUI.StructureComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.Component
  import Phoenix.LiveViewTest
  import LiveforgeUI.StructureComponents

  test "alerts name their body and let callers choose announcement urgency" do
    assigns = %{copy: "<script>unsafe</script>"}

    html =
      rendered_to_string(~H"""
      <.alert id="notice" title="Review needed" tone="warning">
        <:icon>◇</:icon>
        {@copy}
        <:actions><a href="/gallery">Inspect</a></:actions>
      </.alert>
      """)

    assert html =~ ~s(role="note")
    assert html =~ ~s(aria-labelledby="notice-title" aria-describedby="notice-body")
    assert html =~ "&lt;script&gt;unsafe&lt;/script&gt;"
    assert html =~ ~s(href="/gallery")

    for {mode, role} <- [{"polite", "status"}, {"assertive", "alert"}] do
      assert render_component(&alert/1, %{id: "notice", title: "Review", announcement: mode}) =~
               ~s(role="#{role}")
    end
  end

  test "breadcrumbs mark only the last item current and retain native link destinations" do
    html =
      render_component(&breadcrumb/1, %{
        id: "path",
        items: [
          {"Workspace", "/factory"},
          {"Components", "/gallery"},
          {"Button", "/gallery/button"}
        ]
      })

    assert html =~ ~s(aria-label="Breadcrumb")
    assert html =~ ~s(href="/factory")
    assert html =~ ~s(href="/gallery")
    refute html =~ ~s(href="/gallery/button")
    assert length(Regex.scan(~r/aria-current="page"/, html)) == 1
    assert render_component(&breadcrumb/1, %{id: "empty"}) =~ "<ol>"
  end

  test "single toggle group is a native named radio group" do
    html =
      render_component(&toggle_group/1, %{
        id: "layout",
        name: "layout",
        label: "Layout",
        options: [{"List", "list"}, {"Board", "board"}],
        value: "board",
        disabled: true
      })

    assert html =~ "foundation-toggle"
    assert html =~ ~s(<legend)
    assert html =~ ~s(type="radio" name="layout" value="board" checked)
    assert html =~ ~r/<fieldset[^>]*disabled/s
    refute html =~ "phx-hook"
    refute html =~ "aria-pressed"
  end

  test "multiple toggles serialize the empty sentinel and selected choices" do
    html =
      render_component(&toggle_group/1, %{
        id: "channels",
        name: "filters[channels]",
        label: "Channels",
        multiple: true,
        options: [{"Stdout", "stdout"}, {"Stderr", "stderr"}],
        value: ["stderr"],
        disabled: true,
        help: "Choose channels",
        error: "Review selection",
        rest: %{"aria-describedby" => "external"}
      })

    assert html =~ ~s(type="hidden" name="filters[channels][]" value="" disabled)
    assert html =~ ~s(name="filters[channels][]" value="stderr" checked)
    refute html =~ ~s(value="stdout" checked)
    assert html =~ ~s(aria-describedby="external channels-help channels-error")
    assert html =~ ~s(aria-invalid="true")
    ids = Regex.scan(~r/\sid="([^"]+)"/, html) |> Enum.map(&List.last/1)
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "grouped fields preserve external descriptions and caller invalid state" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.field_group id="profile" label="Profile" help="Choose defaults" error="Review defaults" aria-describedby="external" disabled>
        <input name="workspace" value="Demo"/>
      </.field_group>
      """)

    assert html =~ ~s(aria-describedby="external profile-help profile-error")
    assert html =~ ~s(aria-invalid="true")
    assert html =~ ~r/<fieldset[^>]*disabled/s
    assert html =~ ~s(name="workspace")
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.field_group id="invalid-group" label="Profile" aria-invalid="true"><input name="name"/></.field_group>
      <.toggle_group id="invalid-toggle" name="channel" label="Channels" multiple options={[{"Stdout", "stdout"}]} aria-invalid="true"/>
      """)

    assert length(Regex.scan(~r/aria-invalid="true"/, html)) == 2
  end

  test "scroll regions are named and keyboard focusable without a DOM-owning hook" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.scroll_area id="activity" label="Recent activity" orientation="horizontal" size="auto"><p>Check report prepared</p></.scroll_area>
      """)

    assert html =~ "foundation-scroll--horizontal"
    assert html =~ "foundation-scroll--auto"
    assert html =~ ~s(role="region" aria-label="Recent activity" tabindex="0")
    refute html =~ "phx-update"
    refute html =~ "phx-hook"
  end

  test "tables associate native headers and render caller row attributes and cells" do
    assigns = %{rows: [%{name: "Token refresh", duration: 42}]}

    html =
      rendered_to_string(~H"""
      <.table id="checks" caption="Verification checks" rows={@rows} row_attrs={fn _ -> %{class: "selected", "aria-selected": "true"} end}>
        <:col :let={row} label="Check" row_header>{row.name}</:col>
        <:col :let={row} label="Duration" align="right">{row.duration} ms</:col>
      </.table>
      """)

    assert html =~ "<caption"
    assert html =~ "Verification checks"
    assert html =~ ~s(scope="col")
    assert html =~ ~s(scope="row")
    assert html =~ ~s(class="selected")
    assert html =~ "42 ms"
    refute html =~ ~s(role="grid")
    assert html =~ ~s(id="checks-scroll")
  end

  test "empty tables retain headers and span all columns" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.table id="empty" caption="Checks" rows={[]} caption_hidden>
        <:col label="Check">Unused</:col><:col label="Status">Unused</:col>
      </.table>
      """)

    assert html =~ ~s(colspan="2")
    assert html =~ "No records to display."
    assert html =~ ~s(class="sr-only")
    refute html =~ "Unused"
  end

  test "sheets delegate modal IDs, slots, close intent and disabled triggers to shared dialog" do
    for side <- ~w(left right bottom) do
      assigns = %{side: side}

      html =
        rendered_to_string(~H"""
        <.sheet id="details" side={@side} disabled class={["custom-sheet"]}>
          <:trigger>Inspect</:trigger><:title>Execution defaults</:title>
          <p>Caller body</p>
          <:footer><button phx-click={LiveforgeUI.InteractiveComponents.close_dialog("details")}>Done</button></:footer>
        </.sheet>
        """)

      assert html =~ "foundation-sheet--#{side}"
      assert html =~ "custom-sheet"
      assert html =~ ~s(<dialog id="details")
      assert html =~ ~s(phx-hook="PetalAlertDialog")
      assert html =~ ~s(aria-labelledby="details-title")
      assert html =~ ~s(aria-modal="true")
      assert html =~ "Caller body"
      assert html =~ "Done"
      assert html =~ ~r/<button[^>]*disabled/s
      refute html =~ ~s(phx-update="ignore")
    end
  end

  test "native multi-choice events clear all values and preserve sibling state" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, primitive_values: Liveforge.PrimitivesDemo.defaults()}
    }

    {:noreply, changed} =
      LiveforgeWeb.PrimitivesLive.event(socket, "primitive_change", %{
        "primitives" => %{"channels" => ["", "stderr", "events", "invalid"], "layout" => "board"}
      })

    assert changed.assigns.primitive_values["channels"] == ["stderr", "events"]
    assert changed.assigns.primitive_values["layout"] == "board"
    assert changed.assigns.primitive_values["name"] == socket.assigns.primitive_values["name"]

    {:noreply, cleared} =
      LiveforgeWeb.PrimitivesLive.event(changed, "primitive_change", %{
        "primitives" => %{"channels" => [""]}
      })

    assert cleared.assigns.primitive_values["channels"] == []
    assert cleared.assigns.primitive_values["layout"] == "board"
  end

  test "existing settings, directory and queue consumers use shared rendering" do
    for {path, markers} <- [
          {"/gallery/advanced_forms",
           ["foundation-field-group", "foundation-alert", "settings[model]"]},
          {"/factory/tasks", ["foundation-breadcrumb"]},
          {"/gallery/task_queue", ["foundation-table", "aria-pressed", "View session"]}
        ] do
      conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert conn.status == 200
      for marker <- markers, do: assert(conn.resp_body =~ marker)
    end
  end
end
