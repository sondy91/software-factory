defmodule Liveforge.Stories.StackTrace do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.DiagnosticComponents.stack_trace/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for {id, variant} <- [default: "default", empty: "empty", unknown: "unknown"] do
      %Variation{id: id, attributes: Liveforge.Diagnostics.fixture("stack_trace", variant)}
    end
  end
end
