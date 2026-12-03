defmodule Liveforge.Stories.BrandLogo do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeUI.BrandComponents.brand_logo/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default mark sigil) do
      %Variation{
        id: String.to_atom(variant),
        attributes: LiveforgeWeb.BrandFixtures.fixture("brand_logo", variant)
      }
    end
  end
end
