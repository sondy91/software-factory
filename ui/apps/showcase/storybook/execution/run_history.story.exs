defmodule Liveforge.Stories.RunHistory do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.DeliveryComponents.run_history/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default failed empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.Delivery.attributes("run_history", variant),
            :id,
            "story-history-#{variant}"
          )
      }
    end
  end
end
