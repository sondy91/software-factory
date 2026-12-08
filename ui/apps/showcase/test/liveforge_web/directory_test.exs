defmodule LiveforgeWeb.DirectoryTest do
  use ExUnit.Case, async: true

  alias Liveforge.Directory
  alias LiveforgeWeb.{DirectoryLive, Endpoint}

  defp response(path), do: Plug.Test.conn(:get, path) |> Endpoint.call([])

  test "the selected run links to its own task and observable session" do
    conn = response("/factory/runs?selected=1869")
    assert conn.status == 200
    assert conn.resp_body =~ ~s(id="directory-selected")
    assert conn.resp_body =~ ~s(href="/sessions/sf-142/observe")
    assert conn.resp_body =~ ~s(href="/factory/tasks?selected=142")
    assert conn.resp_body =~ "Back to runs"
    assert response("/sessions/sf-142/observe").status == 200

    hidden = response("/factory/runs?scope=live&selected=1867")
    refute hidden.resp_body =~ ~s(id="directory-selected")
    refute hidden.resp_body =~ "Repair workspace cleanup"
  end

  test "the task board and list preserve filters and selection across direct URLs" do
    params = %{"source" => "Linear", "priority" => "high", "selected" => "142"}
    list = Directory.state(:tasks, params)
    board = Directory.state(:tasks, Map.put(params, "view", "board"))
    assert Enum.map(list.rows, & &1.id) == ["142", "143"]
    assert board.rows == list.rows
    assert board.selected.id == list.selected.id

    conn = response(Directory.path(:tasks, board.filters))
    assert conn.status == 200
    assert conn.resp_body =~ ~s(id="directory-board")

    assert conn.resp_body =~
             ~s(href="/factory/tasks?priority=high&amp;selected=142&amp;source=Linear")

    assert conn.resp_body =~ ~s(href="/factory/runs?selected=1869")
    refute conn.resp_body =~ "Record artifact checksums"
  end

  test "filter events replace the current query and retain the active view" do
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, live_action: :tasks}}

    {:noreply, socket} =
      DirectoryLive.handle_params(%{"view" => "board", "selected" => "142"}, "", socket)

    {:noreply, filtered} =
      DirectoryLive.handle_event(
        "directory_filter",
        %{"source" => "Manual", "view" => "list"},
        socket
      )

    assert {:live, :patch, %{to: "/factory/tasks?source=Manual&view=board", kind: :replace}} =
             filtered.redirected
  end

  test "runs facet and sort work together, and unknown query values are ignored" do
    state =
      Directory.state(:runs, %{
        "time" => "hour",
        "sort" => "duration_asc",
        "selected" => "unknown",
        "status" => ["running"],
        "agent" => "unknown"
      })

    assert Enum.map(state.rows, & &1.id) == ["1868", "1869"]
    assert state.filters == %{"time" => "hour", "sort" => "duration_asc"}
    assert is_nil(state.selected)
  end

  test "agents and settings render within the same themed factory navigation" do
    agents = response("/factory/agents?role=builder&selected=worker-5")
    assert agents.status == 200
    assert agents.resp_body =~ "Wraith-05"
    assert agents.resp_body =~ "No recent activity."
    refute agents.resp_body =~ "Wraith-02"

    settings = response("/factory/settings")
    assert settings.status == 200
    assert settings.resp_body =~ "Execution defaults"
    assert settings.resp_body =~ "Require merge approval"
    assert settings.resp_body =~ "Needs attention"
    assert settings.resp_body =~ ~s(id="settings-accent")
    assert settings.resp_body =~ ~s(href="/factory/runs")
  end
end
