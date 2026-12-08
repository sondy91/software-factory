defmodule Liveforge.Stories.FoundationSheet do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PrimitiveExamples.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default left bottom disabled) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "sheet", variant: variant}}
    end
  end
end
