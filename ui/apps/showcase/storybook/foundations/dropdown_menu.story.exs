defmodule Liveforge.Stories.FoundationDropdownMenu do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PrimitiveExamples.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default disabled) do
      %Variation{
        id: String.to_atom(variant),
        attributes: %{name: "dropdown_menu", variant: variant}
      }
    end
  end
end
