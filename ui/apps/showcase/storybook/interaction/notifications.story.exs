defmodule Liveforge.Stories.Notifications do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.MonitoringComponents.notifications/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default empty no_results) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Monitoring.fixture("notifications", variant)
      }
    end
  end
end
