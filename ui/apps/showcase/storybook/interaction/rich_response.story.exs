defmodule Liveforge.Stories.RichResponse do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.RichResponseComponents.rich_response/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for {variant, id} <- [
          {"default", :default},
          {"streaming", :streaming},
          {"code", :code},
          {"plain", :plain},
          {"empty", :empty},
          {"restricted", :restricted}
        ] do
      %Variation{
        id: id,
        attributes:
          Map.put(Liveforge.RichResponse.fixture(variant), :id, "story-rich-response-#{variant}")
      }
    end
  end
end
