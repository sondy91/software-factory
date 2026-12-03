defmodule ConsumerSmoke.Test do
  use ExUnit.Case
  import Phoenix.LiveViewTest

  test "an independent endpoint renders the package, not the showcase" do
    refute Code.ensure_loaded?(LiveforgeWeb.CatalogLive)
    refute Code.ensure_loaded?(Liveforge.Application)
    conn = Plug.Test.conn(:get, "/") |> ConsumerSmoke.Endpoint.call([])
    assert conn.status == 200
    assert conn.resp_body =~ "Independent consumer"
    assert conn.resp_body =~ "Components from a dependency"
    assert conn.resp_body =~ "consumer-workers"
    assert conn.resp_body =~ "NumberStepper"
    assert conn.resp_body =~ "ThemePicker"
    assert conn.resp_body =~ "/liveforge-ui/liveforge_ui.css"
    assert conn.resp_body =~ "/assets/app.mjs"

    {:noreply, socket} =
      ConsumerSmoke.SampleLive.handle_event("increment", %{}, %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}, count: 0}
      })

    assert socket.assigns.count == 1
  end

  test "package asset delivery is independent and contains no application control events" do
    for {url, file} <- [
          {"/liveforge-ui/liveforge_ui.css", "liveforge_ui.css"},
          {"/liveforge-ui/hooks.mjs", "hooks.mjs"},
          {"/assets/app.mjs", nil}
        ] do
      conn = Plug.Test.conn(:get, url) |> ConsumerSmoke.Endpoint.call([])
      assert conn.status == 200

      if file,
        do:
          assert(
            conn.resp_body ==
              File.read!(Application.app_dir(:liveforge_ui, "priv/static/" <> file))
          )

      refute conn.resp_body =~ "controls:invalidate"
      refute conn.resp_body =~ "foundation:composer-clear"
    end
  end

  test "package imports compile without starting a library supervisor" do
    assert LiveforgeUI.version() == "0.1.0"
    refute Keyword.has_key?(Application.spec(:liveforge_ui, :mod) || [], :start)

    html =
      render_component(&LiveforgeUI.InputComponents.input_field/1, %{
        id: "separate",
        name: "name",
        label: "Name"
      })

    assert html =~ "separate"
  end
end
