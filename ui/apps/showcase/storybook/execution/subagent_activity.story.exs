defmodule Liveforge.Stories.SubagentActivity do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.InsightComponents.subagent_activity/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default failed empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.FactoryInsights.attributes("subagent_activity", variant),
            :id,
            "story-subagent-#{variant}"
          )
      }
    end
  end
end
