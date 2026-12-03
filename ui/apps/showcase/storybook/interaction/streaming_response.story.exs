defmodule Liveforge.Stories.StreamingResponse do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ResponseComponents.streaming_response/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("streaming_response")
end
