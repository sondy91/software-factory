defmodule Liveforge.Stories.DiffViewer do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ReviewComponents.diff_viewer/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("diff_viewer")
end
