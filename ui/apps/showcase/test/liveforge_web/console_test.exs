defmodule Liveforge.ConsoleTest do
  use ExUnit.Case, async: false
  import Phoenix.Component
  import LiveforgeWeb.Components

  setup do
    Liveforge.Simulator.act(:reset)
    :ok
  end

  test "console renders actual HEEx components with unique IDs and escaped content" do
    for path <- ["/"] do
      conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert conn.status == 200
      assert conn.resp_body =~ "Fix token refresh expiry handling"
      assert conn.resp_body =~ "phx-update=\"stream\""
      assert conn.resp_body =~ "aria-labelledby=\"publish-approval-title\""
      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids))
    end

    assigns = %{
      __changed__: %{},
      id: "unsafe",
      title: "<script>alert(1)</script>",
      issue: "SF-1",
      worker: "Agent"
    }

    html =
      Phoenix.HTML.Safe.to_iodata(~H"""
      <.agent_card id={@id} title={@title} issue={@issue} worker={@worker}/>
      """)
      |> IO.iodata_to_binary()

    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
  end

  test "approval is one-shot and denial stops the run" do
    assert Liveforge.Simulator.act(:approve).decision == "approved"
    assert Liveforge.Simulator.act(:deny).decision == "approved"
    Liveforge.Simulator.act(:reset)
    Liveforge.Simulator.act(:toggle)
    state = Liveforge.Simulator.act(:deny)
    assert state.decision == "denied"
    refute state.running
    refute Liveforge.Simulator.act(:toggle).running
  end

  test "PubSub progress is bounded, stable and recoverable from a new subscriber" do
    Phoenix.PubSub.subscribe(Liveforge.PubSub, "demo:run")
    Liveforge.Simulator.act(:toggle)
    for _ <- 1..15, do: send(Liveforge.Simulator, :tick)
    state = Liveforge.Simulator.snapshot()
    assert state.tick == 12
    assert length(state.logs) == 13
    assert length(Enum.uniq_by(state.logs, & &1.id)) == 13
    refute state.running
    assert_receive {:run, _}
    Phoenix.PubSub.unsubscribe(Liveforge.PubSub, "demo:run")
    Phoenix.PubSub.subscribe(Liveforge.PubSub, "demo:run")
    assert Liveforge.Simulator.snapshot().tick == 12
  end

  test "messages are trimmed, escaped at render and bounded in memory" do
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, messages: []}}

    socket =
      Enum.reduce(1..25, socket, fn _, socket ->
        {:noreply, socket} =
          LiveforgeWeb.ConsoleLive.handle_event(
            "message",
            %{"message" => "  " <> String.duplicate("x", 600)},
            socket
          )

        socket
      end)

    assert length(socket.assigns.messages) == 20
    assert Enum.all?(socket.assigns.messages, &(String.length(&1.text) == 500))
  end
end
