defmodule FactoryConsole.Application do
  use Application

  @impl true
  def start(_type, _args) do
    Supervisor.start_link(
      [{Phoenix.PubSub, name: FactoryConsole.PubSub}, FactoryConsole.Endpoint],
      strategy: :one_for_one,
      name: FactoryConsole.Supervisor
    )
  end
end
