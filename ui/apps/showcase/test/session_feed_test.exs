defmodule Liveforge.SessionFeedTest do
  use ExUnit.Case, async: true
  alias Liveforge.{SessionFeed, FixtureSessionAdapter, SessionBrowser}

  defmodule Source do
    def snapshot(_), do: Process.get(:feed_snapshot)
  end

  test "all fixture sessions replay coherent source traces, messages and linked logs" do
    for session <- SessionBrowser.sessions() do
      assert {:ok, snap} = SessionFeed.snapshot(session.id)
      assert snap.cursor == length(snap.events)
      assert Enum.map(snap.events, & &1.seq) == Enum.to_list(1..snap.cursor)
      assert length(Enum.uniq_by(snap.events, & &1.id)) == snap.cursor
      projection = SessionFeed.project(snap.events)
      assert Enum.map(projection.messages, & &1.role) == ["operator", "agent"]

      assert Enum.all?(SessionBrowser.events(session.id), fn event ->
               Enum.any?(projection.timeline, &(&1.id == event.id))
             end)

      assert Enum.all?(projection.output, fn line ->
               Enum.any?(projection.timeline, &(&1.id == line.event_id))
             end)

      assert {:ok, first} = SessionFeed.read_after(snap, 0, 3)
      assert length(first) == 3
      assert SessionFeed.visible(snap, 3) == first
      assert {:ok, []} = SessionFeed.read_after(snap, snap.cursor, 50)
      assert {:error, :invalid_cursor} = SessionFeed.read_after(snap, snap.cursor + 1, 1)
      assert {:error, :invalid_cursor} = SessionFeed.read_after(snap, 0, 51)
    end

    assert {:error, :not_found} = SessionFeed.snapshot("missing")
  end

  test "rejects malformed, cross-attempt, duplicate and uncorrelated records" do
    {:ok, raw} = FixtureSessionAdapter.snapshot("sf-142")
    [first, second | rest] = raw.events

    for events <- [
          [Map.put(first, :seq, 2), second | rest],
          [first, Map.put(second, :id, first.id) | rest],
          [first, Map.put(second, :attempt_id, "other") | rest],
          [Map.put(first, :id, "bad id"), second | rest],
          [Map.delete(first, :title), second | rest],
          [first, Map.put(second, :correlation_id, "unknown") | rest],
          List.duplicate(first, 201)
        ] do
      Process.put(:feed_snapshot, {:ok, %{raw | events: events, cursor: length(events)}})
      assert {:error, :invalid_snapshot} = SessionFeed.snapshot("sf-142", Source)
    end
  end

  test "drops unrecognized fields and nested input" do
    {:ok, raw} = FixtureSessionAdapter.snapshot("sf-142")
    events = Enum.map(raw.events, fn e -> Map.put(e, :secret, %{arbitrary: "secret"}) end)
    Process.put(:feed_snapshot, {:ok, %{raw | events: events}})
    assert {:ok, clean} = SessionFeed.snapshot("sf-142", Source)
    refute Enum.any?(clean.events, &Map.has_key?(&1, :secret))
    approval = Enum.find(clean.events, &(&1.kind == "approval"))
    assert approval.input == %{}
  end

  test "message display metadata matches the conversation envelope limits" do
    {:ok, raw} = FixtureSessionAdapter.snapshot("sf-142")
    [first | rest] = raw.events

    Process.put(
      :feed_snapshot,
      {:ok, %{raw | events: [Map.put(first, :time, String.duplicate("x", 129)) | rest]}}
    )

    assert {:error, :invalid_snapshot} = SessionFeed.snapshot("sf-142", Source)
  end

  test "a maximal valid message feed is fully represented by the conversation" do
    {:ok, raw} = FixtureSessionAdapter.snapshot("sf-142")
    first = hd(raw.events)
    events = for seq <- 1..200, do: %{first | id: "message-#{seq}", seq: seq}
    Process.put(:feed_snapshot, {:ok, %{raw | events: events, cursor: 200}})
    assert {:ok, snapshot} = SessionFeed.snapshot("sf-142", Source)
    messages = SessionFeed.project(snapshot.events).messages
    assert length(LiveforgeWeb.ObservationComponents.normalize_messages(messages)) == 200
  end
end
