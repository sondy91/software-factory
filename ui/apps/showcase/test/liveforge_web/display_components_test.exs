defmodule LiveforgeUI.DisplayComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.Component
  import Phoenix.LiveViewTest
  import LiveforgeUI.DisplayComponents

  test "badge escapes labels and exposes a decorative dot" do
    assigns = %{label: "<script>unsafe</script>"}

    html =
      rendered_to_string(~H"""
      <.badge tone="warning" dot>{@label}</.badge>
      """)

    assert html =~ "foundation-badge--warning"
    assert html =~ "&lt;script&gt;unsafe&lt;/script&gt;"
    assert html =~ ~s(aria-hidden="true")
    refute html =~ ~s(role="status")
  end

  test "avatars provide initials, accessible identity and hook-based image fallback" do
    html =
      render_component(&avatar/1, %{
        id: "worker",
        name: "Build Agent",
        src: "/images/avatar-geometric.svg"
      })

    assert html =~ ~s(role="img" aria-label="Build Agent")
    assert html =~ ">BA</span>"
    assert html =~ ~s(phx-hook="AvatarImage")
    assert html =~ ~s(alt="")
    assert html =~ ~s(id="worker-image")

    decorative =
      render_component(&avatar/1, %{id: "worker", name: "Build Agent", decorative: true})

    refute decorative =~ "role=\"img\""
    assert decorative =~ ~s(aria-hidden="true")
  end

  test "avatar uses a useful fallback for blank names and Unicode initials" do
    assert render_component(&avatar/1, %{id: "blank", name: " "}) =~ ">?</span>"
    assert render_component(&avatar/1, %{id: "unicode", name: "Éva Li"}) =~ ">ÉL</span>"
  end

  test "separators distinguish presentation from semantic orientation" do
    html = render_component(&separator/1, %{})
    assert html =~ ~s(role="presentation" aria-hidden="true")
    refute html =~ "aria-orientation"
    html = render_component(&separator/1, %{orientation: "vertical", decorative: false})
    assert html =~ ~s(role="separator" aria-orientation="vertical")
  end

  test "native progress clamps values and labels the range" do
    for {input, expected} <- [{-5, 0}, {0, 0}, {50.5, 50.5}, {250, 100}] do
      html = render_component(&progress/1, %{label: "Verification", value: input})
      assert html =~ ~s(value="#{expected}")
      assert html =~ ~s(aria-label="Verification")
    end

    html = render_component(&progress/1, %{label: "Verification", value: 40, max: 80})
    assert html =~ ~s(max="80" value="40")
  end

  test "indeterminate progress omits value instead of presenting a false zero" do
    html = render_component(&progress/1, %{label: "Preparing"})
    refute html =~ "value="
    assert html =~ "In progress"
    assert_raise ArgumentError, fn -> render_component(&progress/1, %{label: "Bad", max: 0}) end
  end

  test "skeleton bricks are decorative and can disable animation" do
    html = render_component(&skeleton/1, %{shape: "circle", animation: "none"})
    assert html =~ "pc-skeleton--anim-none"
    assert html =~ ~s(aria-hidden="true")
    refute html =~ "role=\"status\""
  end

  test "empty state associates text and renders caller-owned real navigation" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.empty_state id="empty" title="No reports" description="Try another filter.">
        <:icon>◇</:icon>
        <p>Extra context</p>
        <:actions><a href="/gallery">Browse components</a></:actions>
      </.empty_state>
      """)

    assert html =~ ~s(aria-labelledby="empty-title" aria-describedby="empty-description")
    assert html =~ ~s(href="/gallery")
    assert html =~ "Extra context"
  end

  test "pagination clamps boundaries and provides named finite native navigation" do
    html =
      render_component(&pagination/1, %{
        id: "pages",
        label: "Report pages",
        page: 200,
        total_pages: 10,
        path: "/reports?page=:page"
      })

    assert html =~ ~s(aria-label="Report pages")
    assert html =~ ~s(aria-current="page">10)
    assert html =~ ~s(href="/reports?page=9")
    refute html =~ ~s(href="/reports?page=11")
    html = render_component(&pagination/1, %{id: "pages", page: -1, total_pages: 0})
    assert html =~ ~s(aria-current="page">1)
    refute html =~ ~s(href="/0")
  end

  test "large pagination is windowed and event mode remains caller-owned" do
    html =
      render_component(&pagination/1, %{
        id: "pages",
        page: 5000,
        total_pages: 10000,
        on_change: "report_page"
      })

    assert byte_size(html) < 15000
    assert html =~ ~s(phx-click="report_page")
    assert html =~ ~s(phx-value-page="5001")
    assert html =~ ~s(aria-current="page">5000)
    refute html =~ "href="
  end

  test "page events preserve sibling values and reject malformed parameters" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, primitive_values: Liveforge.PrimitivesDemo.defaults()}
    }

    {:noreply, changed} =
      LiveforgeWeb.PrimitivesLive.event(socket, "primitive_page", %{"page" => "3"})

    assert changed.assigns.primitive_values["page"] == "3"
    assert changed.assigns.primitive_values["name"] == socket.assigns.primitive_values["name"]

    for value <- ["0", "-1", "10001", "1x", String.duplicate("9", 1000), %{}, nil] do
      {:noreply, rejected} =
        LiveforgeWeb.PrimitivesLive.event(changed, "primitive_page", %{"page" => value})

      assert rejected.assigns == changed.assigns
    end
  end

  test "the original avatar asset is served and error responses have a safe template" do
    conn = Plug.Test.conn(:get, "/images/avatar-geometric.svg") |> LiveforgeWeb.Endpoint.call([])
    assert conn.status == 200
    assert conn.resp_body =~ "<svg"
    assert LiveforgeWeb.ErrorHTML.render("404.html", %{}) == "Not Found"
    assert LiveforgeWeb.ErrorHTML.render("500.html", %{}) == "Internal Server Error"
  end

  test "native gallery page links seed page state and examples contain working anchors" do
    conn = Plug.Test.conn(:get, "/gallery/pagination?page=3") |> LiveforgeWeb.Endpoint.call([])
    assert conn.status == 200
    assert conn.resp_body =~ "Page 3 of 10"
    conn = Plug.Test.conn(:get, "/gallery/empty_state") |> LiveforgeWeb.Endpoint.call([])
    assert conn.resp_body =~ ~s(href="/gallery/verification_checks")
  end
end
