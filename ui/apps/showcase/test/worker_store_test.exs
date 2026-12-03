defmodule Liveforge.WorkerStoreTest do
  use ExUnit.Case, async: true
  alias Liveforge.WorkerStore

  test "validates worker configuration and rejects malformed values" do
    attrs =
      WorkerStore.normalize(%{
        "name" => " Builder ",
        "role" => "builder",
        "model" => "gpt-6.1-terra",
        "capacity" => "2"
      })

    assert WorkerStore.validate(attrs) == %{}
    assert attrs["name"] == "Builder"

    invalid =
      WorkerStore.normalize(%{
        "name" => "",
        "role" => "admin",
        "model" => "unknown",
        "capacity" => "0"
      })

    assert Map.keys(WorkerStore.validate(invalid)) |> Enum.sort() == ~w(capacity model name role)
  end

  test "creates immutable IDs and preserves status on updates" do
    {:ok, state} = WorkerStore.init(:ok)
    attrs = %{"name" => "Demo", "role" => "tester", "model" => "gpt-6.1-sol", "capacity" => "3"}
    {:reply, {:ok, created}, state} = WorkerStore.handle_call({:save, nil, attrs}, nil, state)
    assert created.id == "worker-6"
    assert created.connection_status == "offline"
    assert created.last_check_in == nil

    {:reply, {:ok, updated}, state} =
      WorkerStore.handle_call({:save, created.id, Map.put(attrs, "name", "Updated")}, nil, state)

    assert updated.id == created.id
    assert updated.connection_status == "offline"
    assert updated.name == "Updated"

    assert {:reply, {:error, :not_found}, ^state} =
             WorkerStore.handle_call({:save, "missing", attrs}, nil, state)

    assert {:reply, {:error, errors}, ^state} =
             WorkerStore.handle_call({:save, nil, Map.put(attrs, "capacity", "9")}, nil, state)

    assert errors["capacity"]
  end
end
