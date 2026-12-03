defmodule Liveforge.Application do
  use Application

  def start(_type, _args) do
    Supervisor.start_link(
      [
        {Phoenix.PubSub, name: Liveforge.PubSub},
        Liveforge.Simulator,
        Liveforge.SessionControlStore,
        Liveforge.ResponseDemo,
        Liveforge.TaskIntakeStore,
        Liveforge.WorkerStore,
        LiveforgeWeb.Endpoint
      ],
      strategy: :one_for_one,
      name: Liveforge.Supervisor
    )
  end
end
