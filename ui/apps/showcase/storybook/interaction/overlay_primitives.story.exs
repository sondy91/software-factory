defmodule Liveforge.Stories.OverlayPrimitives do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.OverlayComponents.overlay_primitives/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default readonly empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.Overlays.attributes("overlay_primitives", variant),
            :id,
            "overlay-#{variant}"
          )
      }
    end
  end
end
