defmodule Liveforge.Stories.ThemePicker do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeUI.ThemeComponents.theme_picker/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    [%Variation{id: :default, attributes: %{id: "storybook-accent", show_label: true}}]
  end
end
