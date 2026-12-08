defmodule Liveforge.Stories.FoundationAlert do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PrimitiveExamples.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default info success warning danger) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "alert", variant: variant}}
    end
  end
end
