defmodule Liveforge.Stories.FoundationPagination do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PrimitiveExamples.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default middle last single large) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "pagination", variant: variant}}
    end
  end
end
