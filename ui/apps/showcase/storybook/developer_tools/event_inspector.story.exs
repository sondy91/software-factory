defmodule Liveforge.Stories.EventInspector do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.SessionComponents.event_inspector/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("event_inspector")
end
