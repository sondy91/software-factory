defmodule FactoryConsole.BoundaryTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.{Endpoint, Fixtures, Router}

  test "the single route serves a static LiveView placeholder" do
    assert [%{verb: :get, path: "/"}] = Phoenix.Router.routes(Router)
    response = Phoenix.ConnTest.dispatch(Plug.Test.conn(:get, "/"), Endpoint, :get, "/", nil)
    assert response.status == 200
    assert response.resp_body =~ "Factory console fixture foundation"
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
    assert Endpoint.__sockets__() == []

    assert FactoryConsole.Supervisor
           |> Supervisor.which_children()
           |> Enum.map(&elem(&1, 0))
           |> Enum.sort() == [FactoryConsole.Endpoint, Phoenix.PubSub.Supervisor]

    assert Mix.Project.config()[:deps] |> Keyword.keys() |> Enum.sort() ==
             [:bandit, :jason, :phoenix, :phoenix_live_view]
  end
end
