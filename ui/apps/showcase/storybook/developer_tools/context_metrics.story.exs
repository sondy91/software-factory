defmodule Liveforge.Stories.ContextMetrics do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.InsightComponents.context_metrics/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default unknown overlimit empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.FactoryInsights.attributes("context_metrics", variant),
            :id,
            "story-context-#{variant}"
          )
      }
    end
  end
end
