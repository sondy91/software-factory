defmodule Liveforge.Stories.OutputControls do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ExplorerComponents.output_controls/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("output_controls")
end
