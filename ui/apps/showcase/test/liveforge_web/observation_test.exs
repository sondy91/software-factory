defmodule Liveforge.ObservationTest do
  use ExUnit.Case, async: false
  alias LiveforgeWeb.{ObservationLive, CatalogLive}

  defp socket do
    %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}},
      private: %{live_temp: %{}, lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }
  end

  defp loaded(id \\ "sf-142"), do: ObservationLive.load(socket(), id)
  defp params(socket, extra), do: Map.put(extra, "context-token", socket.assigns.observe_context)

  defp act(socket, action),
    do: ObservationLive.event(socket, "observe_action", params(socket, %{"action" => action}))

  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  test "each observed session renders scoped conversation, split panes and linked events" do
    for session <- Liveforge.SessionBrowser.sessions() do
      conn = response("/sessions/#{session.id}/observe")
      assert conn.status == 200

      for text <- [
            session.title,
            session.id <> "-run-1",
            session.id <> "-attempt-1",
            "observe-chat",
            "observe-timeline",
            "observe-trace",
            "observe-output",
            "PetalResizable",
            "Local fixture replay"
          ] do
        assert conn.resp_body =~ text
      end

      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids))
    end

    assert response("/sessions/missing/observe").resp_body =~ "Session not found"
  end

  test "timeline and conversation select one visible event and intersect output filters" do
    initial = loaded()

    {:noreply, filtered} =
      ObservationLive.event(
        initial,
        "observe_filter",
        params(initial, %{"query" => "expired", "channel" => "stderr"})
      )

    {:noreply, selected} =
      ObservationLive.event(
        filtered,
        "observe_select",
        params(filtered, %{"event-id" => "evt-003"})
      )

    assert selected.assigns.observe_event.exit_code == 1
    assert [line] = selected.assigns.observe_output
    assert line.event_id == "evt-003" and line.channel == "stderr"

    {:noreply, message} =
      ObservationLive.event(
        selected,
        "observe_select",
        params(selected, %{"event-id" => "evt-001"})
      )

    assert message.assigns.observe_event.kind == "message"
    assert message.assigns.observe_output == []
    {:noreply, clear} = ObservationLive.event(message, "observe_clear", params(message, %{}))
    assert clear.assigns.observe_query == "expired" and length(clear.assigns.observe_output) == 1

    {:noreply, same} =
      ObservationLive.event(clear, "observe_select", params(clear, %{"event-id" => "forged"}))

    assert same.assigns == clear.assigns
  end

  test "replay advances a bounded ordered prefix and selection cannot reveal future events" do
    initial = loaded()
    {:noreply, reset} = act(initial, "reset")
    assert reset.assigns.observe_cursor == 0
    assert reset.assigns.observe_projection == %{timeline: [], output: [], messages: []}

    {:noreply, future} =
      ObservationLive.event(reset, "observe_select", params(reset, %{"event-id" => "evt-003"}))

    assert future.assigns.observe_event == nil
    {:noreply, first} = act(reset, "step")
    assert first.assigns.observe_cursor == 1
    assert [%{id: "evt-001"}] = first.assigns.observe_projection.messages

    complete =
      Enum.reduce(1..40, first, fn _, acc ->
        {:noreply, next} = act(acc, "step")
        next
      end)

    assert complete.assigns.observe_cursor == complete.assigns.observation.cursor
    refute complete.assigns.observe_playing
  end

  test "pause, reset and navigation invalidate pending replay ticks and action tokens" do
    {:noreply, reset} = act(loaded(), "reset")
    {:noreply, playing} = act(reset, "play")
    old_tick = {:observe_tick, playing.assigns.observe_context, playing.assigns.observe_tick}
    {:noreply, one} = ObservationLive.info(playing, old_tick)
    assert one.assigns.observe_cursor == 1
    {:noreply, paused} = act(one, "pause")
    {:noreply, ignored} = ObservationLive.info(paused, old_tick)
    assert ignored.assigns == paused.assigns
    next = ObservationLive.load(playing, "sf-144")
    {:noreply, ignored} = ObservationLive.info(next, old_tick)
    assert ignored.assigns == next.assigns

    {:noreply, ignored} =
      ObservationLive.event(next, "observe_action", params(playing, %{"action" => "reset"}))

    assert ignored.assigns == next.assigns
  end

  test "resize and reset require trusted group and context and never patch geometry from receipts" do
    initial = loaded()

    payload = %{
      "id" => "observe-split-group",
      "context_token" => initial.assigns.observe_context,
      "sizes" => [35, 65]
    }

    {:noreply, updated} = ObservationLive.event(initial, "observe_resize", payload)
    assert updated.assigns.observe_layout.sizes == [35, 65]
    {:noreply, reset} = ObservationLive.event(updated, "observe_reset_layout", payload)

    assert reset.private.live_temp.push_events == [
             [
               "workspace:reset",
               %{id: "observe-split-group", context_token: initial.assigns.observe_context}
             ]
           ]

    {:noreply, same} =
      ObservationLive.event(initial, "observe_resize", Map.put(payload, "id", "forged"))

    assert same.assigns.observe_layout == initial.assigns.observe_layout
  end

  test "native example delegates selection and gallery rejects inactive events" do
    initial = loaded()

    {:noreply, selected} =
      Liveforge.Stories.SessionObservation.handle_event(
        "observe_select",
        params(initial, %{"event-id" => "evt-003"}),
        initial
      )

    assert selected.assigns.observe_event.id == "evt-003"

    for path <- [
          "/gallery/session_observation",
          "/gallery/session_conversation",
          "/storybook/examples/session_observation"
        ] do
      assert response(path).status == 200
    end

    {:ok, mounted} = CatalogLive.mount(%{}, %{}, socket())
    {:noreply, away} = CatalogLive.handle_params(%{"id" => "agent_card"}, "", mounted)

    {:noreply, ignored} =
      CatalogLive.handle_event("observe_action", params(away, %{"action" => "reset"}), away)

    assert ignored.assigns == away.assigns
  end

  test "a tool without optional output still appears in traces and payload inspection" do
    initial = loaded()

    events =
      Enum.map(initial.assigns.observation.events, fn e ->
        if e.id == "evt-002", do: %{e | output: nil}, else: e
      end)

    initial =
      Phoenix.Component.assign(initial, :observation, %{
        initial.assigns.observation
        | events: events
      })

    {:noreply, reset} = act(initial, "reset")
    {:noreply, first} = act(reset, "step")
    {:noreply, tool} = act(first, "step")
    assert [%{detail: ""}] = tool.assigns.observe_traces

    {:noreply, selected} =
      ObservationLive.event(tool, "observe_select", params(tool, %{"event-id" => "evt-002"}))

    refute Map.has_key?(selected.assigns.observe_event, :output)
  end
end
