defmodule Liveforge.Stories.MonitoringCharts do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.MonitoringComponents.monitoring_charts/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default partial empty failed) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Monitoring.fixture("monitoring_charts", variant)
      }
    end
  end
end
