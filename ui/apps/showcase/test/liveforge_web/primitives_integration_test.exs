defmodule LiveforgeWeb.PrimitivesIntegrationTest do
  use ExUnit.Case, async: true

  alias LiveforgeWeb.{CatalogLive, Endpoint, PrimitivesLive}
  import Phoenix.LiveViewTest

  defp response(path), do: Plug.Test.conn(:get, path) |> Endpoint.call([])

  defp socket,
    do: %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, flash: %{}},
      private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }

  test "foundations exposes one example per primitive with unique control IDs" do
    conn = response("/foundations")
    assert conn.status == 200
    assert conn.resp_body =~ "UI foundations"

    for {name, _} <- LiveforgeWeb.PrimitiveExamples.examples() do
      assert conn.resp_body =~ ~s(id="foundation-#{name}")
    end

    ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "individual form changes preserve sibling control state and validate required text" do
    {:ok, initial} = PrimitivesLive.mount(%{}, %{}, socket())

    {:noreply, notes} =
      PrimitivesLive.handle_event(
        "primitive_change",
        %{"primitives" => %{"notes" => "\nTwo lines"}},
        initial
      )

    {:noreply, changed} =
      PrimitivesLive.handle_event(
        "primitive_change",
        %{"primitives" => %{"profile" => "thorough", "enabled" => "false"}},
        notes
      )

    assert changed.assigns.primitive_values["notes"] == "\nTwo lines"
    assert changed.assigns.primitive_values["name"] == "Preview workspace"
    assert changed.assigns.primitive_values["profile"] == "thorough"
    assert changed.assigns.primitive_values["enabled"] == "false"

    {:noreply, rejected} =
      PrimitivesLive.handle_event("primitive_save", %{"primitives" => %{"name" => ""}}, changed)

    assert rejected.assigns.primitive_errors["name"] == "Enter a workspace name."
    refute rejected.assigns.primitive_notice

    {:noreply, accepted} =
      PrimitivesLive.handle_event(
        "primitive_save",
        %{"primitives" => %{"name" => "Workspace"}},
        rejected
      )

    assert accepted.assigns.primitive_notice == "Preview values accepted."
  end

  test "the component catalog forwards example form events to the same state owner" do
    {:ok, catalog} = CatalogLive.mount(%{}, %{}, socket())

    {:noreply, changed} =
      CatalogLive.handle_event(
        "primitive_change",
        %{"primitives" => %{"mode" => "automatic", "acknowledged" => "true"}},
        catalog
      )

    assert changed.assigns.primitive_values["mode"] == "automatic"
    assert changed.assigns.primitive_values["acknowledged"] == "true"
  end

  test "checked and unchecked gallery variations seed state without preventing edits" do
    {:ok, catalog} = CatalogLive.mount(%{}, %{}, socket())

    {:noreply, checked} =
      CatalogLive.handle_params(%{"id" => "checkbox", "variant" => "checked"}, "", catalog)

    assert checked.assigns.primitive_values["acknowledged"] == "true"

    {:noreply, changed} =
      CatalogLive.handle_event(
        "primitive_change",
        %{"primitives" => %{"acknowledged" => "false"}},
        checked
      )

    assert changed.assigns.primitive_values["acknowledged"] == "false"

    {:noreply, unchecked} =
      CatalogLive.handle_params(%{"id" => "switch", "variant" => "unchecked"}, "", changed)

    assert unchecked.assigns.primitive_values["enabled"] == "false"
  end

  test "reused forms expose shared fields while retaining original submission names" do
    for {path, field} <- [
          {"/factory/tasks/new", "task[criteria]"},
          {"/factory/settings", "settings[merge_approval]"},
          {"/factory/agents/manage?worker=worker-1", "worker[capacity]"},
          {"/sessions/sf-142", "instruction"}
        ] do
      html = response(path).resp_body
      assert html =~ ~s(name="#{field}")
      assert html =~ "input-field"
    end

    assert response("/factory/tasks?selected=142").resp_body =~ "foundation-card"
    assert response("/factory/settings").resp_body =~ "foundation-card"
  end

  test "shared fields do not duplicate caller-provided accessibility descriptions" do
    html =
      render_component(&LiveforgeUI.InputComponents.input_field/1, %{
        id: "named",
        name: "named",
        label: "Name",
        help: "A workspace name",
        error: "Required",
        rest: %{"aria-describedby" => "extra", "aria-invalid" => "false"}
      })

    assert length(Regex.scan(~r/aria-describedby=/, html)) == 1
    assert length(Regex.scan(~r/aria-invalid=/, html)) == 1
    assert html =~ ~s(aria-describedby="extra named-help named-error")
    assert html =~ ~s(aria-invalid="true")
  end

  test "native checkbox pairs encode unchecked and checked values for the form parser" do
    assert Plug.Conn.Query.decode("preferences%5Balerts%5D=false") == %{
             "preferences" => %{"alerts" => "false"}
           }

    assert Plug.Conn.Query.decode("preferences%5Balerts%5D=false&preferences%5Balerts%5D=true") ==
             %{"preferences" => %{"alerts" => "true"}}
  end
end
