defmodule Liveforge.Stories.SessionList do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ExplorerComponents.session_list/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("session_list")
end
