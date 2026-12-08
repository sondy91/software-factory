defmodule Liveforge.Stories.TestResults do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.DiagnosticComponents.test_results/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for {id, variant} <- [
          default: "default",
          failed: "failed",
          running: "running",
          empty: "empty"
        ] do
      %Variation{id: id, attributes: Liveforge.Diagnostics.fixture("test_results", variant)}
    end
  end
end
