defmodule LiveforgeWeb.WorkerLiveTest do
  use ExUnit.Case, async: true
  alias LiveforgeWeb.Endpoint

  defp response(path), do: Plug.Test.conn(:get, path) |> Endpoint.call([])

  test "existing worker and add form render within agents navigation" do
    existing = response("/factory/agents/manage?worker=worker-1")
    assert existing.status == 200
    assert existing.resp_body =~ "Wraith-01"
    assert existing.resp_body =~ "LAST CHECK-IN"
    assert existing.resp_body =~ "worker-1"
    assert existing.resp_body =~ "No agents are run"
    add = response("/factory/agents/manage")
    assert add.status == 200
    assert add.resp_body =~ "Add worker"
    assert add.resp_body =~ ~s(name="worker[capacity]")
    missing = response("/factory/agents/manage?worker=missing")
    assert missing.resp_body =~ "Worker not found"
    offline = response("/factory/agents/manage?worker=worker-5")
    assert offline.resp_body =~ "Offline"
    assert offline.resp_body =~ "No check-in yet"
  end
end
