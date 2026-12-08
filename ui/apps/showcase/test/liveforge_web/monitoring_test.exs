defmodule LiveforgeWeb.MonitoringTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Monitoring
  alias LiveforgeWeb.MonitoringComponents

  test "notification transitions are bounded and navigation is allowlisted" do
    entries = Monitoring.notifications()
    assert Monitoring.unread(entries) == 2

    {read, "/gallery/monitoring_charts"} =
      Monitoring.transition(entries, %{"action" => "open", "id" => "n-103"})

    assert Monitoring.unread(read) == 1
    {remaining, nil} = Monitoring.transition(read, %{"action" => "dismiss", "id" => "n-103"})
    assert length(remaining) == 2
    {all_read, nil} = Monitoring.transition(remaining, %{"action" => "mark_all"})
    assert Monitoring.unread(all_read) == 0
    unsafe = [%{hd(entries) | destination: "https://example.com"}]
    assert {_, nil} = Monitoring.transition(unsafe, %{"action" => "open", "id" => "n-103"})

    assert {bounded, nil} =
             Monitoring.transition(Enum.map(1..25, &Map.put(hd(entries), :id, "entry-#{&1}")), %{
               "action" => "unknown"
             })

    assert length(bounded) == 20
  end

  test "notification empty, filtered, and escaped content render" do
    assert render_component(
             &MonitoringComponents.notifications/1,
             Monitoring.fixture("notifications", "empty")
           ) =~ "caught up"

    assert render_component(
             &MonitoringComponents.notifications/1,
             Monitoring.fixture("notifications", "no_results")
           ) =~ "No notifications match"

    entry = %{hd(Monitoring.notifications()) | title: "<script>bad</script>"}

    html =
      render_component(&MonitoringComponents.notifications/1, %{id: "safe", entries: [entry]})

    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>bad"
  end

  test "monitoring exposes values and alternate states" do
    html =
      render_component(
        &MonitoringComponents.monitoring_charts/1,
        Monitoring.fixture("monitoring_charts", "default")
      )

    assert html =~ "Worker occupancy"
    assert html =~ "Queue wait (min)"
    assert html =~ "runs / 15 min"
    assert html =~ "14"

    for {variant, text} <- [
          {"empty", "No monitoring data"},
          {"partial", "Some metrics are unavailable"},
          {"failed", "could not be loaded"}
        ] do
      assert render_component(
               &MonitoringComponents.monitoring_charts/1,
               Monitoring.fixture("monitoring_charts", variant)
             ) =~ text
    end
  end

  test "public inputs are bounded and malformed metrics become unavailable" do
    entries =
      Monitoring.normalize_entries(
        Enum.map(1..30, &%{title: String.duplicate("x", 500), id: "entry-#{&1}"})
      )

    assert length(entries) == 20
    assert String.length(hd(entries).title) == 120

    html =
      render_component(&MonitoringComponents.notifications/1, %{
        id: "bad",
        entries: [nil, %{id: "valid", title: 42}]
      })

    assert html =~ "Notification"

    data =
      Monitoring.normalize_metrics(%{
        workers_busy: -1,
        workers_total: 5,
        outcomes: %{passed: 1},
        points: [nil, %{time: "x", wait: -3}]
      })

    assert data.status == :empty
    assert data.workers_total == nil
    assert data.points == []
    points = List.duplicate(%{time: "10:00", wait: 1, duration: 2, throughput: 3}, 100)
    assert length(Monitoring.normalize_metrics(%{points: points}).points) == 60

    assert render_component(&MonitoringComponents.monitoring_charts/1, %{
             id: "bad-metrics",
             data: %{points: "wrong"}
           }) =~ "No monitoring data"
  end

  test "text normalization bounds byte size and rejects invalid UTF-8" do
    flood = "a" <> String.duplicate("\u0301", 100_000)
    [entry] = Monitoring.normalize_entries([%{title: flood, detail: <<255>>, id: "safe"}])
    assert byte_size(entry.title) <= 480
    assert String.valid?(entry.title)
    assert entry.detail == ""
    [invalid] = Monitoring.normalize_entries([%{title: <<255>>, id: "safe"}])
    assert invalid.title == "Notification"
  end

  test "notification IDs reject collisions and duplicates use the first entry" do
    first = %{id: "same", title: "First", destination: "/"}
    second = %{id: "same", title: "Second", destination: "/gallery/monitoring_charts"}
    prefix = String.duplicate("a", 80)

    entries = [
      first,
      second,
      %{id: prefix <> "1"},
      %{id: prefix <> "2"},
      %{id: <<255>>},
      %{id: ""}
    ]

    assert [%{title: "First", id: "same"}] = Monitoring.normalize_entries(entries)

    assert {[%{title: "First", read: true}], "/"} =
             Monitoring.transition(entries, %{"action" => "open", "id" => "same"})

    assert {[], nil} = Monitoring.transition(entries, %{"action" => "dismiss", "id" => "same"})
  end

  test "invalid toast entries leave the socket unchanged" do
    socket = :unchanged_socket

    for entry <- [%{}, %{id: ""}, %{id: <<255>>}, nil, "invalid"] do
      assert MonitoringComponents.notify(socket, entry) == socket
    end
  end
end
