defmodule Liveforge.ResponseDemo do
  @moduledoc "Node-local, non-durable simulation of one finite response. No provider or external work."
  use GenServer
  alias Liveforge.ResponseState, as: State
  @topic "demo:response"
  @chunks [
    "I checked the refresh flow and found the expiry boundary.\n\n**Plan**\n\n- Inspect refresh timing.\n",
    "The token can expire before the refresh request completes.\n\n```elixir\n",
    "refresh_session(token)\n```\n\nNext, I would add a regression test for that boundary.\n",
    "The simulated response is complete.\n\nSee the [session](/sessions/sf-142)."
  ]
  @interval 650
  def topic, do: @topic

  def start_link(opts \\ []),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  def snapshot(server \\ __MODULE__), do: GenServer.call(server, :snapshot)
  def act(action, server \\ __MODULE__), do: GenServer.call(server, {:act, action})
  @doc false
  def tick(server), do: GenServer.call(server, :tick)

  @impl true
  def init(opts),
    do:
      {:ok,
       %{
         snapshot: State.new(),
         token: make_ref(),
         timer: nil,
         auto: Keyword.get(opts, :auto, true)
       }}

  @impl true
  def handle_call(:snapshot, _, state), do: {:reply, state.snapshot, state}

  def handle_call(:tick, _, state) do
    state = advance(state)
    {:reply, state.snapshot, state}
  end

  def handle_call({:act, action}, _, state) do
    result =
      case action do
        "start" -> State.start(state.snapshot)
        "pause" -> State.pause(state.snapshot)
        "resume" -> State.resume(state.snapshot)
        "reset" -> {:ok, State.new(state.snapshot.epoch + 1, "demo-#{state.snapshot.epoch + 1}")}
        _ -> {:error, :invalid_action}
      end

    case result do
      {:ok, snapshot} ->
        state = state |> invalidate() |> Map.put(:snapshot, snapshot) |> schedule()
        broadcast(snapshot)
        {:reply, {:ok, snapshot}, state}

      {:error, reason} ->
        {:reply, {:error, reason, state.snapshot}, state}
    end
  end

  @impl true
  def handle_info(
        {:tick, epoch, token},
        %{token: token, snapshot: %{epoch: epoch, status: "running"}} = state
      ) do
    {:noreply, state |> Map.put(:timer, nil) |> advance() |> schedule()}
  end

  def handle_info({:tick, _, _}, state), do: {:noreply, state}

  defp advance(%{snapshot: %{status: "running"} = snapshot} = state) do
    fragment = Enum.at(@chunks, snapshot.cursor)

    if fragment do
      {:ok, snapshot} =
        State.append(snapshot, %{
          epoch: snapshot.epoch,
          run_id: snapshot.run_id,
          seq: snapshot.cursor + 1,
          text: fragment
        })

      snapshot =
        if snapshot.cursor == length(@chunks),
          do: elem(State.complete(snapshot), 1),
          else: snapshot

      broadcast(snapshot)
      %{state | snapshot: snapshot}
    else
      state
    end
  end

  defp advance(state), do: state

  defp invalidate(state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    %{state | timer: nil, token: make_ref()}
  end

  defp schedule(%{auto: true, snapshot: %{status: "running"}} = state) do
    %{
      state
      | timer: Process.send_after(self(), {:tick, state.snapshot.epoch, state.token}, @interval)
    }
  end

  defp schedule(state), do: state

  defp broadcast(snapshot),
    do:
      Phoenix.PubSub.broadcast(
        Liveforge.PubSub,
        @topic,
        {:response_updated, snapshot.epoch, snapshot.cursor}
      )
end
