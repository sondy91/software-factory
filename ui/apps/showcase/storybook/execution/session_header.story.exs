defmodule Liveforge.Stories.SessionHeader do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.SessionComponents.session_header/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("session_header")
end
