defmodule Liveforge.Stories.FoundationCombobox do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PrimitiveExamples.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <-
          ~w(default invalid disabled empty multiple multiple_empty multiple_limit multiple_disabled remote remote_disabled) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "combobox", variant: variant}}
    end
  end
end
