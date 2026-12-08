defmodule Liveforge.Stories.DataTable do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.OperationComponents.operations_table/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default empty loading filtered) do
      fixture = Liveforge.Operations.table_fixture(variant)

      %Variation{
        id: String.to_atom(variant),
        attributes: Map.merge(fixture, %{id: "story-operations-#{variant}"})
      }
    end
  end
end
