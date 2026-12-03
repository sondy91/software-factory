defmodule Liveforge.Stories.CodeBlock do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ReviewComponents.code_block/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("code_block")
end
