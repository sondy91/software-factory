defmodule Liveforge.Simulator do
  @moduledoc "Shared demo run; snapshots survive LiveView reconnects. No external tools execute."
  use GenServer
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def snapshot, do: GenServer.call(__MODULE__, :snapshot)
  def act(action), do: GenServer.call(__MODULE__, action)

  def init(_) do
    Process.send_after(self(), :tick, 1800)

    {:ok,
     %{
       tick: 0,
       running: false,
       decision: "pending",
       logs: [%{id: 0, text: "Worker ready · isolated workspace /runs/SF-142"}]
     }}
  end

  def handle_call(:snapshot, _, state), do: {:reply, state, state}

  def handle_call(action, _, state) do
    state =
      case action do
        :toggle ->
          if state.decision == "denied" or state.tick == 12,
            do: state,
            else: %{state | running: !state.running}

        :approve ->
          if state.decision == "pending", do: %{state | decision: "approved"}, else: state

        :deny ->
          if state.decision == "pending",
            do: %{state | decision: "denied", running: false},
            else: state

        :reset ->
          %{
            state
            | tick: 0,
              running: false,
              decision: "pending",
              logs: [%{id: 0, text: "Run reset · ready for replay"}]
          }
      end

    broadcast(state)
    {:reply, state, state}
  end

  def handle_info(:tick, state) do
    Process.send_after(self(), :tick, 1800)

    state =
      if state.running and state.tick < 12 do
        n = state.tick + 1

        texts = [
          "Reading issue SF-142",
          "Inspecting authentication boundary",
          "Found 3 affected modules",
          "Planning scoped implementation",
          "Updating token refresh handler",
          "Adding expiry regression coverage",
          "Running mix test",
          "12 tests passed · 0 failures",
          "Reviewing diff · +84 / -21",
          "Preparing pull request summary",
          "Policy check complete",
          "Draft ready for review"
        ]

        %{
          state
          | tick: n,
            running: n < 12,
            logs: Enum.take(state.logs ++ [%{id: n, text: Enum.at(texts, n - 1)}], -100)
        }
      else
        state
      end

    broadcast(state)
    {:noreply, state}
  end

  defp broadcast(state), do: Phoenix.PubSub.broadcast(Liveforge.PubSub, "demo:run", {:run, state})
end
