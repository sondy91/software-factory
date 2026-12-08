defmodule Liveforge.Stories.AgentCard do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.agent_card/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("agent_card")
end
