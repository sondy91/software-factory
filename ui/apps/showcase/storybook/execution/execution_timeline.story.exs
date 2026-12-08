defmodule Liveforge.Stories.ExecutionTimeline do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.SessionComponents.execution_timeline/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("execution_timeline")
end
