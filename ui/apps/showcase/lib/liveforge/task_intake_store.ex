defmodule Liveforge.TaskIntakeStore do
  @moduledoc "Bounded in-memory queue for task intake in the isolated prototype."
  use GenServer
  alias Liveforge.TaskIntake

  @limit 50
  @topic "preview-task-list"

  def start_link(_), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)
  def list, do: GenServer.call(__MODULE__, :list)

  def add(params, reserved_refs \\ []),
    do: GenServer.call(__MODULE__, {:add, params, reserved_refs})

  def subscribe, do: Phoenix.PubSub.subscribe(Liveforge.PubSub, @topic)

  @impl true
  def init(tasks), do: {:ok, tasks}

  @impl true
  def handle_call(:list, _from, tasks), do: {:reply, tasks, tasks}

  def handle_call({:add, params, reserved_refs}, _from, tasks) do
    {values, errors} = TaskIntake.validate(params)
    candidate = TaskIntake.record("preview-#{length(tasks) + 1}", values)

    result =
      cond do
        map_size(errors) > 0 ->
          {:error, errors}

        length(tasks) >= @limit ->
          {:error, %{"form" => "The preview queue is full."}}

        candidate.source_ref &&
            (candidate.source_ref in reserved_refs or
               Enum.any?(tasks, &(&1.source_ref == candidate.source_ref))) ->
          {:error, %{"source_ref" => "This Linear issue is already in the queue."}}

        true ->
          {:ok, candidate}
      end

    case result do
      {:ok, task} ->
        Phoenix.PubSub.broadcast(Liveforge.PubSub, @topic, :preview_tasks_changed)
        {:reply, result, [task | tasks]}

      {:error, _} ->
        {:reply, result, tasks}
    end
  end
end
