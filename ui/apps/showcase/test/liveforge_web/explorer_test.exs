defmodule Liveforge.ExplorerTest do
  use ExUnit.Case, async: false
  alias Liveforge.SessionBrowser
  alias LiveforgeWeb.SessionLive
  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  defp socket(params) do
    initial = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        selected_event: nil,
        output_query: "",
        channel: "all",
        correlated_event: ""
      }
    }

    {:noreply, socket} = SessionLive.handle_params(params, "", initial)
    socket
  end

  test "session search matches identifiers, worker and branch and combines state filtering" do
    assert Enum.map(SessionBrowser.filter_sessions("Wraith-03", "failed"), & &1.id) == ["sf-144"]
    assert SessionBrowser.filter_sessions("Wraith-03", "complete") == []
    assert length(SessionBrowser.filter_sessions("SF-", "all")) == 4
    assert SessionBrowser.find("../private") == nil
  end

  test "output filtering intersects channel, text and event correlation" do
    lines = SessionBrowser.output("sf-142")
    assert length(SessionBrowser.filter_output(lines, "EXPIRED", "stderr", "evt-003")) == 1
    assert SessionBrowser.filter_output(lines, "EXPIRED", "stdout", "evt-003") == []
    assert SessionBrowser.filter_output(lines, "", "all", "unknown") == []
    assert SessionBrowser.output("unknown") == []
  end

  test "all session routes render distinct identities and report unknown sessions" do
    for session <- SessionBrowser.sessions() do
      conn = response("/sessions/#{session.id}")
      assert conn.status == 200
      assert conn.resp_body =~ session.title
      assert conn.resp_body =~ session.branch
      assert conn.resp_body =~ "explorer-output"
      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids))
    end

    assert response("/sessions/missing").resp_body =~ "Session not found"
    assert response("/sessions?q=does-not-match").resp_body =~ "No sessions match these filters"
  end

  test "selecting an event correlates output without discarding text or channel filters" do
    socket = socket(%{"id" => "sf-142"})

    {:noreply, socket} =
      SessionLive.handle_event(
        "filter_output",
        %{"query" => "expired", "channel" => "stderr"},
        socket
      )

    {:noreply, socket} =
      SessionLive.handle_event("select_event", %{"event-id" => "evt-003"}, socket)

    assert socket.assigns.selected_event.exit_code == 1
    assert length(socket.assigns.output_lines) == 1
    assert socket.assigns.correlated_event == "evt-003"

    {:noreply, empty} =
      SessionLive.handle_event("select_event", %{"event-id" => "evt-002"}, socket)

    assert empty.assigns.output_lines == []
    {:noreply, all} = SessionLive.handle_event("clear_event", %{}, empty)
    assert length(all.assigns.output_lines) == 1

    {:noreply, unchanged} =
      SessionLive.handle_event("select_event", %{"event-id" => "not-an-event"}, all)

    assert unchanged.assigns == all.assigns
  end

  test "NDJSON export contains exactly the visible correlated output and has stable fields" do
    conn = response("/sessions/sf-142/output?channel=stderr&query=expired&event_id=evt-003")
    assert conn.status == 200

    assert Plug.Conn.get_resp_header(conn, "content-type") |> List.first() =~
             "application/x-ndjson"

    assert Plug.Conn.get_resp_header(conn, "content-disposition") == [
             "attachment; filename=\"sf-142-output.ndjson\""
           ]

    [line] = String.split(conn.resp_body, "\n", trim: true)
    record = Jason.decode!(line)
    assert record["channel"] == "stderr"
    assert record["event_id"] == "evt-003"
    assert record["id"] == "sf-142-4"
    assert response("/sessions/unknown/output").status == 404
    assert response("/sessions/sf-142/output?query=nonexistent").resp_body == ""
  end

  test "completed session output is consistent with its outcome" do
    session = SessionBrowser.find("sf-145")
    assert session.status == "complete"
    assert Enum.all?(SessionBrowser.output(session.id), &(&1.channel == "stdout"))

    assert Enum.any?(
             SessionBrowser.events(session.id),
             &(&1.id == "evt-003" and &1.exit_code == 0)
           )
  end
end
