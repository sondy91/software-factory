defmodule LiveforgeWeb.ChoiceExtensionsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias LiveforgeUI.{ChoiceComponents}
  alias LiveforgeWeb.{PrimitivesLive}
  alias Liveforge.{ChoiceDemo, PrimitivesDemo}

  test "multiple choice uses a blank sentinel, native array select and ordered chips" do
    html =
      render_component(&ChoiceComponents.combobox_field/1, %{
        id: "channels",
        name: "settings[channels]",
        label: "Channels",
        multiple: true,
        max_items: 3,
        options: [{"Stdout", "stdout"}, {"Stderr", "stderr"}],
        value: ["stderr", "stdout"]
      })

    assert html =~ ~s(type="hidden" name="settings[channels][]" value="")
    assert html =~ ~s(name="settings[channels][]")
    assert html =~ ~r/<select[^>]*multiple/s
    assert html =~ ~s(aria-multiselectable="true")
    assert html =~ ~s(data-max-items="3")
    assert html =~ ~s(data-order="[&quot;stderr&quot;,&quot;stdout&quot;]")
    assert html =~ ~s(aria-label="Remove Stderr")
    assert html =~ ~s(id="channels-chips" phx-update="ignore")
    ids = Regex.scan(~r/\sid="([^"]+)"/, html) |> Enum.map(&List.last/1)
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "array names are not doubled and disabled state covers chips and posted inputs" do
    html =
      render_component(&ChoiceComponents.combobox_field/1, %{
        id: "channels",
        name: "channels[]",
        label: "Channels",
        multiple: true,
        disabled: true,
        options: [{"Stdout", "stdout"}],
        value: ["stdout"]
      })

    refute html =~ "[][]"
    assert html =~ ~r/<fieldset[^>]*disabled/s
    assert html =~ ~r/<input[^>]*type="hidden"[^>]*disabled/s
    assert html =~ ~r/<select[^>]*disabled/s
    assert html =~ ~r/<input[^>]*role="combobox"[^>]*disabled/s
  end

  test "remote options preserve the selected server label and explicit DOM boundaries" do
    html =
      render_component(&ChoiceComponents.combobox_field/1, %{
        id: "worker",
        name: "worker",
        label: "Assigned worker",
        value: "worker-auth",
        options: ChoiceDemo.option("worker-auth"),
        remote_event: "find_workers",
        remote_target: "#worker-component",
        search_timeout: 1000,
        help: "Find a worker",
        error: "Review worker",
        rest: %{"aria-describedby" => "external"}
      })

    assert html =~ ~s(data-remote-event="find_workers")
    assert html =~ ~s(data-remote-target="#worker-component")
    assert html =~ ~s(data-search-timeout="1000")
    assert html =~ ~s(id="worker-search-status" phx-update="ignore")
    assert html =~ ~s(data-described-by="external worker-help worker-validation-error")
    assert html =~ "Build · Authentication"
    assert html =~ ~s(value="worker-auth" selected)
    refute html =~ ~r/<select[^>]*phx-update="ignore"/s
  end

  test "caller invalid state survives without an error string" do
    html =
      render_component(&ChoiceComponents.combobox_field/1, %{
        id: "worker",
        name: "worker",
        label: "Worker",
        options: [],
        rest: %{"aria-invalid" => "true"}
      })

    assert html =~ ~s(data-invalid="true")
  end

  test "choice limits and timeout contracts reject invalid configuration" do
    for attributes <- [
          %{max_items: 0},
          %{max_items: -1},
          %{search_timeout: 1},
          %{search_timeout: 60001}
        ] do
      assert_raise ArgumentError, fn ->
        render_component(
          &ChoiceComponents.combobox_field/1,
          Map.merge(%{id: "choices", name: "choices", label: "Choices", options: []}, attributes)
        )
      end
    end
  end

  test "search results are bounded local records, empty queries and failures have defined replies" do
    assert length(ChoiceDemo.search("").results) == 8

    assert Enum.all?(
             ChoiceDemo.search(" AUTH ").results,
             &String.contains?(String.downcase(&1.text), "auth")
           )

    assert ChoiceDemo.search("zzzz") == %{results: []}
    assert ChoiceDemo.search("offline").error =~ "unavailable"

    for input <- [nil, %{}, String.duplicate("x", 400)] do
      assert %{error: _, results: []} = ChoiceDemo.search(input)
    end
  end

  test "LiveView search replies leave form selection unchanged" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, primitive_values: PrimitivesDemo.defaults()}
    }

    {:reply, %{results: results}, same} =
      PrimitivesLive.event(socket, "primitive_search_workers", "auth")

    assert length(results) == 2
    assert same.assigns == socket.assigns

    {:reply, %{error: _}, same} =
      PrimitivesLive.event(socket, "primitive_search_workers", "offline")

    assert same.assigns == socket.assigns
  end

  test "clear-all sentinel and submitted multiple order are normalized without accepting unknown values" do
    values =
      PrimitivesDemo.normalize(
        Map.merge(PrimitivesDemo.defaults(), %{
          "output_channels" => ["", "stderr", "stdout", "stderr", "metrics", "events", "unknown"]
        })
      )

    assert values["output_channels"] == ["stderr", "stdout", "metrics"]

    assert PrimitivesDemo.normalize(Map.put(values, "output_channels", [""]))["output_channels"] ==
             []

    assert PrimitivesDemo.normalize(Map.put(values, "selected_worker", "untrusted-id"))[
             "selected_worker"
           ] == ""
  end

  test "new choices stay selected across unrelated field events and the catalog forwards searches" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        primitive_values: PrimitivesDemo.defaults(),
        primitive_notice: nil
      }
    }

    {:noreply, selected} =
      PrimitivesLive.event(socket, "primitive_change", %{
        "primitives" => %{
          "selected_worker" => "test-session",
          "output_channels" => ["", "events"]
        }
      })

    {:noreply, sibling} =
      PrimitivesLive.event(selected, "primitive_change", %{
        "primitives" => %{"notes" => "Keep the selected worker"}
      })

    assert sibling.assigns.primitive_values["selected_worker"] == "test-session"
    assert sibling.assigns.primitive_values["output_channels"] == ["events"]

    {:reply, %{results: _}, _} =
      LiveforgeWeb.CatalogLive.handle_event("primitive_search_workers", "test", socket)
  end

  test "each declared primitive names an actual public API and explicit browser acceptance remains open" do
    entries = Enum.filter(Liveforge.Catalog.entries(), &(&1["layer"] == "primitive"))
    assert length(entries) == 56

    for entry <- entries do
      module = Module.concat([entry["module"]])
      Code.ensure_loaded!(module)

      assert function_exported?(module, String.to_existing_atom(entry["function"]), 1),
             entry["name"]

      assert File.regular?(entry["source"])
    end
  end
end
