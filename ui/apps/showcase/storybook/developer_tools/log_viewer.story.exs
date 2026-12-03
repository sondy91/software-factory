defmodule Liveforge.Stories.LogViewer do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.log_viewer/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("log_viewer")
end
