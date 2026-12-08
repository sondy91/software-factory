defmodule Liveforge.Stories.ChatThread do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.Components.chat_thread/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("chat_thread")
end
