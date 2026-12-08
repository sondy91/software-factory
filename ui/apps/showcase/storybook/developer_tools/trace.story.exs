defmodule Liveforge.Stories.Trace do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ReviewComponents.trace/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("trace")
end
