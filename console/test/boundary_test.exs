defmodule FactoryConsole.BoundaryTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Endpoint, Fixtures, Router}

  test "routes serve the read-only inbox and detail LiveViews" do
    assert [
             %{verb: :get, path: "/"},
             %{verb: :get, path: "/runs/:id"},
             %{verb: :get, path: "/guild"}
           ] =
             Phoenix.Router.routes(Router)

    for path <- ["/", "/runs/fixture-4"] do
      response = Phoenix.ConnTest.dispatch(Plug.Test.conn(:get, path), Endpoint, :get, path, nil)
      assert response.status == 200
    end

    assert Phoenix.ConnTest.dispatch(Plug.Test.conn(:get, "/"), Endpoint, :get, "/", nil).resp_body =~
             "Factory runs"
  end

  test "write verbs have no route and the snapshots are immutable" do
    now = ~U[2026-01-01 12:00:00Z]
    before = Fixtures.snapshots(now)

    for method <- [:post, :put, :patch, :delete] do
      response =
        Phoenix.ConnTest.dispatch(Plug.Test.conn(method, "/"), Endpoint, method, "/", nil)

      assert response.status == 404
    end

    assert Fixtures.snapshots(now) == before
  end

  test "only local presentation processes and dependencies are configured" do
    assert Endpoint.config(:http)[:ip] == {127, 0, 0, 1}
    refute Endpoint.config(:server)
    assert [{"/live", Phoenix.LiveView.Socket, _opts}] = Endpoint.__sockets__()

    assert FactoryConsole.Supervisor
           |> Supervisor.which_children()
           |> Enum.map(&elem(&1, 0))
           |> Enum.sort() == [FactoryConsole.Endpoint, Phoenix.PubSub.Supervisor]

    assert Mix.Project.config()[:deps] |> Enum.map(&elem(&1, 0)) |> Enum.sort() ==
             [:bandit, :jason, :lazy_html, :phoenix, :phoenix_live_view]
  end
end
