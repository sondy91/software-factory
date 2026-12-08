defmodule ConsumerSmoke.Application do
  use Application

  def start(_, _) do
    Supervisor.start_link([{Phoenix.PubSub, name: ConsumerSmoke.PubSub}, ConsumerSmoke.Endpoint],
      strategy: :one_for_one,
      name: ConsumerSmoke.Supervisor
    )
  end
end
