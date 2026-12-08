defmodule Liveforge.Stories.Approval do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.approval/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("approval")
end
