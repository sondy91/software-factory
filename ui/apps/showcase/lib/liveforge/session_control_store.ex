defmodule Liveforge.SessionControlStore do
  @moduledoc "Node-local demo snapshots with serialized transitions and PubSub updates. Not durable storage."
  use GenServer
  alias Liveforge.{SessionBrowser, SessionControlState}
  @topic "demo:session-controls"
  def topic, do: @topic
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def snapshot(id), do: GenServer.call(__MODULE__, {:snapshot, id})
  def sessions, do: GenServer.call(__MODULE__, :sessions)
  def act(id, params), do: GenServer.call(__MODULE__, {:act, id, params})
  def reset, do: GenServer.call(__MODULE__, :reset)
  @impl true
  def init(_), do: {:ok, initial()}
  @impl true
  def handle_call({:snapshot, id}, _, states), do: {:reply, Map.get(states, id), states}

  def handle_call(:sessions, _, states),
    do:
      {:reply,
       Enum.map(SessionBrowser.sessions(), fn session ->
         control = Map.fetch!(states, session.id)

         %{
           session
           | status: control.status,
             activity: if(control.revision == 0, do: session.activity, else: control.notice)
         }
       end), states}

  def handle_call({:act, id, params}, _, states) do
    case SessionControlState.transition(Map.get(states, id), params) do
      {:ok, state} ->
        Phoenix.PubSub.broadcast(Liveforge.PubSub, @topic, {:session_control, id, state})
        {:reply, {:ok, state}, Map.put(states, id, state)}

      {:error, reason} ->
        {:reply, {:error, reason, Map.get(states, id)}, states}
    end
  end

  def handle_call(:reset, _, _) do
    states = initial()

    Enum.each(states, fn {id, state} ->
      Phoenix.PubSub.broadcast(Liveforge.PubSub, @topic, {:session_control, id, state})
    end)

    {:reply, :ok, states}
  end

  defp initial, do: Map.new(SessionBrowser.sessions(), &{&1.id, SessionControlState.new(&1)})
end
