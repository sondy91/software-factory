defmodule LiveforgeWeb.FoundationExtensionsTest do
  use ExUnit.Case, async: false
  import Phoenix.Component
  import Phoenix.LiveViewTest
  alias LiveforgeUI.{FormPrimitives, UtilityPrimitives}
  alias LiveforgeWeb.{FoundationLabLive}

  defp socket do
    %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}, private: %{live_temp: %{}}}
  end

  defp mounted do
    {:ok, socket} = FoundationLabLive.mount(%{}, %{}, socket())
    socket
  end

  test "form adapter respects unused markers, submit override and translation" do
    form =
      to_form(%{"name" => "", "_unused_name" => ""},
        as: :preview,
        errors: [name: {"at least %{count} characters", [count: 3]}]
      )

    before =
      render_component(&FormPrimitives.form_control/1, %{field: form[:name], label: "Name"})

    refute before =~ "at least 3 characters"

    after_submit =
      render_component(&FormPrimitives.form_control/1, %{
        field: form[:name],
        label: "Name",
        show_errors: true
      })

    assert after_submit =~ "at least 3 characters"
    assert after_submit =~ ~s(aria-invalid="true")
    assert after_submit =~ ~s(name="preview[name]")
  end

  test "form adapter never echoes password values and ignores unused structured error metadata" do
    form = to_form(%{"password" => "do-not-echo"}, as: :preview)

    html =
      render_component(&FormPrimitives.form_control/1, %{
        field: form[:password],
        label: "Password",
        type: "password"
      })

    refute html =~ "do-not-echo"
    assert FormPrimitives.translate_error({"is invalid", [enum: ["one", "two"]]}) == "is invalid"
  end

  test "stepper has decimal constraints, readonly actions and positive step contract" do
    html =
      render_component(&FormPrimitives.number_input/1, %{
        id: "budget",
        name: "budget",
        label: "Budget",
        value: "1.25",
        min: "0.25",
        max: "3",
        step: "0.25",
        readonly: true
      })

    assert html =~ ~s(step="0.25")
    assert html =~ ~s(value="1.25")
    assert html =~ "Decrease Budget"
    assert length(Regex.scan(~r/<button[^>]*disabled/, html)) == 2

    assert_raise ArgumentError, fn ->
      render_component(&FormPrimitives.number_input/1, %{id: "n", name: "n", label: "N", step: 0})
    end
  end

  test "mixed state extends the native checkbox without replacing form semantics" do
    html =
      render_component(&LiveforgeUI.InputComponents.checkbox_field/1, %{
        id: "all",
        name: "all",
        label: "All tasks",
        indeterminate: true
      })

    assert html =~ ~s(phx-hook="MixedCheckbox")
    assert html =~ ~s(data-mixed="true")
    assert html =~ ~s(type="checkbox")
    assert html =~ ~s(type="hidden" name="all" value="false")
  end

  test "capacity uses meter semantics and validates bounds" do
    html =
      render_component(&UtilityPrimitives.meter/1, %{
        id: "capacity",
        label: "Capacity",
        value: 150
      })

    assert html =~ ~s(<meter id="capacity" min="0" max="100" value="100")
    refute html =~ "progressbar"

    assert_raise ArgumentError, fn ->
      render_component(&UtilityPrimitives.meter/1, %{
        id: "m",
        label: "M",
        value: 1,
        min: 5,
        max: 5
      })
    end
  end

  test "date range keeps field names and reciprocal bounds, without a custom date parser" do
    html =
      render_component(&FormPrimitives.date_range/1, %{
        id: "period",
        name: "period",
        label: "Period",
        from: "2026-12-01",
        to: "2026-12-02",
        error: "Review dates"
      })

    assert html =~ ~s(name="period[from]")
    assert html =~ ~s(name="period[to]")
    assert html =~ ~s(min="2026-12-01")
    assert html =~ ~s(max="2026-12-02")
    assert html =~ ~s(aria-describedby="period-error")
  end

  test "standalone tree uses upstream behavior and explicit server ownership" do
    html =
      render_component(&UtilityPrimitives.tree_view/1, %{
        id: "files",
        label: "Files",
        items: LiveforgeWeb.ExtensionExamples.tree_items(),
        expanded: ["lib"],
        selected: "session.ex",
        on_expand: "expand",
        on_select: "select"
      })

    assert html =~ ~s(phx-hook="PetalTree")
    assert html =~ ~s(role="tree")
    assert html =~ ~s(aria-expanded="true")
    assert html =~ ~s(aria-selected="true")
    assert html =~ "expand"
  end

  test "checkable menu items have distinct semantics and escaped labels" do
    for kind <- ~w(checkbox radio) do
      html =
        render_component(&UtilityPrimitives.menu_choice/1, %{
          label: "<script>unsafe</script>",
          checked: true,
          kind: kind,
          disabled: true
        })

      assert html =~ ~s(role="menuitem#{kind}")
      assert html =~ ~s(aria-checked="true")
      assert html =~ "&lt;script&gt;"
      refute html =~ "<script>"
    end
  end

  test "lab validates settings, rejects reversed dates and bounds tags" do
    socket = mounted()

    {:noreply, invalid} =
      FoundationLabLive.handle_event(
        "lab_save",
        %{"settings" => %{"name" => "", "workers" => "99"}},
        socket
      )

    refute invalid.assigns.form.source.valid?
    assert invalid.assigns.form.errors != []

    {:noreply, valid} =
      FoundationLabLive.handle_event(
        "lab_save",
        %{"settings" => %{"name" => "Factory", "workers" => "4"}},
        invalid
      )

    assert valid.assigns.form.source.valid?
    assert valid.assigns.notice == "Preview settings accepted."

    {:noreply, reversed} =
      FoundationLabLive.handle_event(
        "lab_range",
        %{"period" => %{"from" => "2026-12-03", "to" => "2026-12-01"}},
        valid
      )

    assert reversed.assigns.range_error != nil

    {:reply, %{accepted: true}, tagged} =
      FoundationLabLive.handle_event("lab_tag_add", %{"tag" => "  testing  "}, reversed)

    assert "testing" in tagged.assigns.tags

    {:reply, %{accepted: false}, unchanged} =
      FoundationLabLive.handle_event("lab_tag_add", %{"tag" => "testing"}, tagged)

    assert unchanged.assigns.tags == tagged.assigns.tags

    {:reply, %{accepted: false}, _} =
      FoundationLabLive.handle_event("lab_tag_add", %{"tag" => String.duplicate("x", 33)}, tagged)

    full = Phoenix.Component.assign(tagged, :tags, Enum.map(1..8, &to_string/1))

    {:reply, %{accepted: false}, _} =
      FoundationLabLive.handle_event("lab_tag_add", %{"tag" => "ninth"}, full)
  end

  test "tree events are allowlisted and sibling patches preserve expansion/selection" do
    {:noreply, chosen} =
      FoundationLabLive.handle_event("lab_tree_select", %{"id" => "session.ex"}, mounted())

    {:noreply, patched} = FoundationLabLive.handle_event("lab_follow", %{}, chosen)
    assert patched.assigns.selected == "session.ex"
    assert patched.assigns.expanded == ["lib"]

    {:noreply, rejected} =
      FoundationLabLive.handle_event("lab_tree_select", %{"id" => "private"}, patched)

    assert rejected.assigns.selected == "session.ex"

    {:noreply, closed} =
      FoundationLabLive.handle_event("lab_tree_expand", %{"id" => "lib"}, rejected)

    assert closed.assigns.expanded == []
  end

  test "uploads use bounded real UploadConfig; empty consume and unknown cancellation are safe" do
    socket = mounted()
    assert socket.assigns.uploads.context.max_entries == 3
    assert socket.assigns.uploads.context.max_file_size == 1_000_000
    assert socket.assigns.uploads.context.accept == ".txt,.md,.json"
    {:noreply, waiting} = FoundationLabLive.handle_event("lab_upload_save", %{}, socket)
    assert waiting.assigns.upload_receipts == []
    assert waiting.assigns.notice =~ "Wait for valid uploads"

    {:noreply, _} =
      FoundationLabLive.handle_event("lab_upload_cancel", %{"ref" => "not-present"}, waiting)
  end

  test "upload receipt hashes actual bytes across chunks and retains only bounded metadata" do
    path =
      Path.join(System.tmp_dir!(), "foundation-upload-#{System.unique_integer([:positive])}.txt")

    content = String.duplicate("private fixture text\n", 4000)
    File.write!(path, content)
    on_exit(fn -> File.rm(path) end)

    receipt =
      FoundationLabLive.upload_receipt(path, %{
        client_name: String.duplicate("x", 180),
        client_size: byte_size(content)
      })

    assert receipt.sha256 == Base.encode16(:crypto.hash(:sha256, content), case: :lower)
    assert receipt.bytes == byte_size(content)
    assert String.length(receipt.name) == 120
    assert Enum.sort(Map.keys(receipt)) == [:bytes, :name, :sha256]
    refute inspect(receipt) =~ "private fixture text"
  end

  test "icon API exposes only retained assets and supports named standalone icons" do
    for name <- LiveforgeUI.Icons.names() do
      html = render_component(&LiveforgeUI.Icons.icon/1, %{name: name, label: "Preview icon"})
      assert html =~ ~s(aria-label="Preview icon")
      assert html =~ ~s(role="img")
    end

    assert_raise ArgumentError, fn ->
      render_component(&LiveforgeUI.Icons.icon/1, %{name: "missing"})
    end
  end

  test "composer bounds messages and scopes the reset event" do
    {:noreply, sent} =
      FoundationLabLive.handle_event(
        "lab_message",
        %{"message" => "  Retry failed checks  "},
        mounted()
      )

    assert sent.assigns.messages == ["Retry failed checks"]
    assert inspect(sent.private) =~ "foundation:composer-clear"

    {:noreply, unchanged} =
      FoundationLabLive.handle_event(
        "lab_message",
        %{"message" => String.duplicate("a", 501)},
        sent
      )

    assert unchanged.assigns.messages == sent.assigns.messages
  end

  test "lab and every new specimen route render without duplicate IDs" do
    paths = [
      "/foundations/lab" | Enum.map(LiveforgeWeb.ExtensionExamples.names(), &("/gallery/" <> &1))
    ]

    for path <- paths do
      conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert conn.status == 200, path
      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids)), path
    end
  end
end
