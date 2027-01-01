defmodule FactoryConsole.GuildLiveTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint FactoryConsole.Endpoint

  test "guild shows one verified quest, provenance, and the persistent worker" do
    {:ok, _view, html} = live(build_conn(), "/guild")

    assert html =~ "Agent Guild"
    assert html =~ "worker:builder-1"
    assert html =~ "State: verified"
    assert html =~ "criterion.accepted"
    assert html =~ "Human acceptance is unknown"
  end
end
