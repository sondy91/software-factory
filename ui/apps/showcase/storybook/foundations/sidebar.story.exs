defmodule Liveforge.Stories.FoundationSidebar do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PrimitiveExamples.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "sidebar", variant: variant}}
    end
  end
end
