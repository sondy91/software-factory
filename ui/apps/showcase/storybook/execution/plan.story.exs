defmodule Liveforge.Stories.Plan do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.plan/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("plan")
end
