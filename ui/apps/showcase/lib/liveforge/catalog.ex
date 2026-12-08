defmodule Liveforge.Catalog do
  @moduledoc "Compile-time catalog shared by the gallery and agent-readable registry. No dynamic template evaluation."
  @path Path.expand("../../registry/components.json", __DIR__)
  @external_resource @path
  @entries @path |> File.read!() |> Jason.decode!() |> Map.fetch!("components")
  @groups ["Execution", "Developer tools", "Interaction", "Foundations", "Compositions"]
  def entries, do: @entries
  def groups, do: @groups
  def find(name), do: Enum.find(@entries, &(&1["name"] == name))

  def counts do
    %{
      total: length(@entries),
      ready: Enum.count(@entries, &(&1["stage"] == "ready")),
      prototypes: Enum.count(@entries, &(&1["stage"] == "prototype")),
      planned: Enum.count(@entries, &(&1["stage"] == "planned")),
      components: Enum.count(@entries, &(&1["kind"] == "component")),
      compositions: Enum.count(@entries, &(&1["kind"] == "composition"))
    }
  end

  def filter(params) do
    query =
      params |> Map.get("q", "") |> String.slice(0, 120) |> String.trim() |> String.downcase()

    Enum.filter(@entries, fn entry ->
      Map.get(params, "group", "") in ["", entry["group"]] and
        Map.get(params, "stage", "") in ["", entry["stage"]] and
        Map.get(params, "kind", "") in ["", entry["kind"]] and
        String.contains?(
          String.downcase(Enum.join([entry["title"], entry["name"], entry["description"]], " ")),
          query
        )
    end)
  end
end
