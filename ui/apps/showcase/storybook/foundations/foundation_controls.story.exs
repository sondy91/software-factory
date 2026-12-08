defmodule Liveforge.Stories.FoundationControls do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.FoundationComponents.foundation_controls/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations,
    do: [
      %Variation{id: :default, attributes: %{id: "story-foundation", model: "auto"}},
      %Variation{id: :disabled, attributes: %{id: "story-foundation-disabled", disabled: true}}
    ]
end
