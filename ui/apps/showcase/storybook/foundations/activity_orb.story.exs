defmodule Liveforge.Stories.ActivityOrb do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.activity_orb/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("activity_orb")
end
