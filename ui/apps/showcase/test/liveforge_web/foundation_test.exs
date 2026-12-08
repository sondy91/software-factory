defmodule Liveforge.FoundationTest do
  use ExUnit.Case, async: false
  alias LiveforgeWeb.{FoundationComponents, ConsoleLive}
  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  defp socket,
    do: %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        foundation_model: "auto",
        foundation_notice: "Ready",
        messages: []
      }
    }

  test "free Petal components render through the catalog, console and interactive Storybook" do
    for path <- ["/gallery/foundation_controls", "/storybook/examples/petal_integration"] do
      conn = response(path)
      assert conn.status == 200
      assert conn.resp_body =~ "pc-button"
      assert conn.resp_body =~ "pc-select"
      assert conn.resp_body =~ "PetalAlertDialog"
      assert conn.resp_body =~ "read_file"
    end

    html = response("/").resp_body
    assert html =~ "PetalChatComposer"
    assert html =~ "PetalChatScroll"
    assert html =~ "phx-update=\"ignore\""
    assert html =~ "hero-arrow-up"
    assert html =~ "id=\"chat-composer\""
    assert html =~ "data-accent=\"neutral\""
  end

  test "execution profiles accept only known values, and demo confirmations do not execute a run" do
    Liveforge.Simulator.act(:reset)
    before = Liveforge.Simulator.snapshot()

    {:noreply, changed} =
      FoundationComponents.handle_demo_event("foundation_model", %{"profile" => "deep"}, socket())

    assert changed.assigns.foundation_model == "deep"

    {:noreply, rejected} =
      FoundationComponents.handle_demo_event(
        "foundation_model",
        %{"profile" => "<script>"},
        changed
      )

    assert rejected.assigns.foundation_model == "deep"

    {:noreply, confirmed} =
      FoundationComponents.handle_demo_event("foundation_confirm", %{}, rejected)

    assert confirmed.assigns.foundation_notice == "Preview profile confirmed: deep."
    assert Liveforge.Simulator.snapshot() == before
  end

  test "chat acknowledgement clears only the submitting composer after accepting bounded text" do
    {:noreply, sent} =
      ConsoleLive.handle_event(
        "message",
        %{"message" => "  <script>example</script>  ", "_composer" => "chat-composer"},
        socket()
      )

    assert sent.assigns.messages == [%{role: "Austin", text: "<script>example</script>"}]

    assert Phoenix.LiveView.Utils.get_push_events(sent) == [
             ["pc-chat-set-input", %{id: "chat-composer", value: ""}]
           ]

    {:noreply, empty} =
      ConsoleLive.handle_event(
        "message",
        %{"message" => "  ", "_composer" => "chat-composer"},
        socket()
      )

    assert Phoenix.LiveView.Utils.get_push_events(empty) == []

    {:noreply, invalid} =
      ConsoleLive.handle_event(
        "message",
        %{"message" => "hello", "_composer" => "not a DOM id"},
        socket()
      )

    assert Phoenix.LiveView.Utils.get_push_events(invalid) == []
  end

  test "chat messages remain escaped after replacing the rendering foundation" do
    import Phoenix.Component
    import LiveforgeWeb.Components

    assigns = %{
      __changed__: %{},
      messages: [%{role: "Wraith-01", text: "<script>unsafe</script>"}]
    }

    html =
      Phoenix.HTML.Safe.to_iodata(~H"""
      <.chat_thread id="escape-check" messages={@messages}/>
      """)
      |> IO.iodata_to_binary()

    assert html =~ "&lt;script&gt;unsafe&lt;/script&gt;"
    refute html =~ "<script>unsafe</script>"
  end
end
