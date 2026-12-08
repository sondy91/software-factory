defmodule Liveforge.WorkerStore do
  @moduledoc "In-memory worker configuration for the shared factory preview; no execution or credentials."
  use GenServer

  @roles ~w(builder planner tester reviewer)
  @models ~w(gpt-6.1-terra gpt-6.1-sol)
  @max_workers 40
  @topic "preview-worker-list"

  def start_link(opts \\ []),
    do: GenServer.start_link(__MODULE__, :ok, Keyword.put_new(opts, :name, __MODULE__))

  def list, do: GenServer.call(__MODULE__, :list)
  def get(id), do: Enum.find(list(), &(&1.id == id))
  def save(id, attrs), do: GenServer.call(__MODULE__, {:save, id, attrs})
  def subscribe, do: Phoenix.PubSub.subscribe(Liveforge.PubSub, @topic)
  def roles, do: @roles
  def models, do: @models

  def normalize(attrs) do
    for key <- ~w(name role model capacity), into: %{} do
      value =
        case attrs[key] do
          value when is_binary(value) -> value |> String.slice(0, 101) |> String.trim()
          _ -> ""
        end

      {key, value}
    end
  end

  def validate(attrs) do
    %{}
    |> error("name", attrs["name"] == "", "Enter a worker name.")
    |> error("name", String.length(attrs["name"]) > 80, "Use 80 characters or fewer.")
    |> error("role", attrs["role"] not in @roles, "Choose a valid role.")
    |> error("model", attrs["model"] not in @models, "Choose a valid model.")
    |> error(
      "capacity",
      attrs["capacity"] not in Enum.map(1..8, &to_string/1),
      "Choose a capacity from 1 to 8."
    )
  end

  defp error(errors, key, true, message), do: Map.put(errors, key, message)
  defp error(errors, _, false, _), do: errors

  @impl true
  def init(:ok) do
    workers =
      for {n, role, model, status, check_in} <- [
            {1, "builder", "gpt-6.1-terra", "online", "2 minutes ago"},
            {2, "planner", "gpt-6.1-sol", "online", "4 minutes ago"},
            {3, "tester", "gpt-6.1-sol", "offline", "2 hours ago"},
            {4, "reviewer", "gpt-6.1-sol", "online", "8 minutes ago"},
            {5, "builder", "gpt-6.1-terra", "offline", nil}
          ] do
        %{
          id: "worker-#{n}",
          name: "Wraith-0#{n}",
          role: String.capitalize(role),
          role_key: role,
          model: model,
          capacity: 1,
          connection_status: status,
          last_check_in: check_in
        }
      end

    {:ok, %{workers: workers, next_id: 6}}
  end

  @impl true
  def handle_call(:list, _, state), do: {:reply, state.workers, state}

  def handle_call({:save, id, raw}, _, state) do
    attrs = normalize(raw)
    errors = validate(attrs)
    existing = Enum.find(state.workers, &(&1.id == id))

    cond do
      errors != %{} ->
        {:reply, {:error, errors}, state}

      id != nil and existing == nil ->
        {:reply, {:error, :not_found}, state}

      is_nil(id) and length(state.workers) >= @max_workers ->
        {:reply, {:error, %{"form" => "The preview worker list is full."}}, state}

      true ->
        worker =
          Map.merge(
            existing ||
              %{id: "worker-#{state.next_id}", connection_status: "offline", last_check_in: nil},
            %{
              name: attrs["name"],
              role: String.capitalize(attrs["role"]),
              role_key: attrs["role"],
              model: attrs["model"],
              capacity: String.to_integer(attrs["capacity"])
            }
          )

        workers =
          if existing,
            do: Enum.map(state.workers, fn w -> if w.id == id, do: worker, else: w end),
            else: state.workers ++ [worker]

        Phoenix.PubSub.broadcast(Liveforge.PubSub, @topic, :preview_workers_changed)

        {:reply, {:ok, worker},
         %{
           state
           | workers: workers,
             next_id: if(existing, do: state.next_id, else: state.next_id + 1)
         }}
    end
  end
end
