defmodule Liveforge.Stories.LoadingIndicator do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeUI.BrandComponents.loading_indicator/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default brand small) do
      %Variation{
        id: String.to_atom(variant),
        attributes: LiveforgeWeb.BrandFixtures.fixture("loading_indicator", variant)
      }
    end
  end
end
