defmodule Liveforge.Stories.FileTree do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ReviewComponents.file_tree/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("file_tree")
end
