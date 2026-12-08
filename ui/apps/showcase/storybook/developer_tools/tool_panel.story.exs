defmodule Liveforge.Stories.ToolPanel do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.tool_panel/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("tool_panel")
end
