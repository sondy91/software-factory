defmodule Liveforge.CatalogTest do
  use ExUnit.Case, async: false
  alias Liveforge.Catalog
  alias LiveforgeWeb.CatalogLive

  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  test "registry distinguishes existing source, planned work and composed screens" do
    assert Catalog.counts() == %{
             total: 132,
             ready: 0,
             prototypes: 132,
             planned: 0,
             components: 119,
             compositions: 13
           }

    for entry <- Catalog.entries() do
      assert entry["group"] in Catalog.groups()
      assert entry["stage"] in ~w(prototype planned)
      assert entry["preview"] == (entry["stage"] == "prototype")
      if entry["preview"], do: assert(File.regular?(entry["source"]))
      if entry["kind"] == "composition", do: assert(Enum.all?(entry["includes"], &Catalog.find/1))
    end

    names = Enum.map(Catalog.entries(), & &1["name"])
    assert length(names) == length(Enum.uniq(names))
  end

  test "filters combine search, collection, type and readiness without fuzzy stage claims" do
    assert Enum.map(
             Catalog.filter(%{
               "q" => "STDERR",
               "group" => "Developer tools",
               "stage" => "prototype"
             }),
             & &1["name"]
           ) == ["event_inspector", "output_controls"]

    assert length(Catalog.filter(%{"kind" => "composition"})) == 13
    assert Catalog.filter(%{"q" => "does not exist"}) == []
    assert Catalog.filter(%{"stage" => "ready"}) == []
  end

  test "every catalog entry and variation renders with unique IDs" do
    for entry <- Catalog.entries(), variant <- Enum.uniq([""] ++ entry["variants"]) do
      path = CatalogLive.catalog_url(%{"id" => entry["name"], "variant" => variant})
      conn = response(path)
      assert conn.status == 200, path
      assert conn.resp_body =~ entry["title"]

      if entry["stage"] == "planned",
        do: assert(conn.resp_body =~ "No component source or preview yet")

      ids = Regex.scan(~r/\sid="([^"]+)"/, conn.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids)), path
    end
  end

  test "empty results and unknown entries explain how to recover" do
    assert response("/gallery?q=nonexistent-fixture").resp_body =~ "No matching entries"
    assert response("/gallery/unknown-component").resp_body =~ "Catalog entry not found"

    assert response("/gallery/agent_card?variant=unsupported").resp_body =~
             ~s(data-state="running")
  end

  test "catalog approvals remain local and reject subsequent decisions" do
    Liveforge.Simulator.act(:reset)
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, decision: "pending"}}
    {:noreply, socket} = CatalogLive.handle_event("approve", %{}, socket)
    assert socket.assigns.decision == "approved"
    {:noreply, socket} = CatalogLive.handle_event("deny", %{}, socket)
    assert socket.assigns.decision == "approved"
    assert Liveforge.Simulator.snapshot().decision == "pending"
  end

  test "URL filters survive direct navigation and escape user text" do
    url =
      CatalogLive.catalog_url(%{
        "id" => "agent_card",
        "q" => "<script> & x",
        "stage" => "prototype"
      })

    assert url =~ "/gallery/agent_card?"
    assert response(url).resp_body =~ "&lt;script&gt;"
    refute response(url).resp_body =~ "<script> & x"
  end
end
