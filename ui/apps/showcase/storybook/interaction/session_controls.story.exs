defmodule Liveforge.Stories.SessionControls do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ControlComponents.session_controls/1
  def render_source, do: :function
  def layout, do: :one_column
  def variations, do: Liveforge.StoryFixtures.variations("intervention_controls")
end
