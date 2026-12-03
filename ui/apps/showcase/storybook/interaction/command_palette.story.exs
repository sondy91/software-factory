defmodule Liveforge.Stories.CommandPalette do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.NavigationComponents.command_palette/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations,
    do: [
      %Variation{
        id: :default,
        attributes: LiveforgeWeb.NavigationComponents.attributes("command_palette", "default")
      },
      %Variation{
        id: :empty,
        attributes:
          Map.put(
            LiveforgeWeb.NavigationComponents.attributes("command_palette", "empty"),
            :id,
            "empty-palette"
          )
      },
      %Variation{
        id: :dialog,
        attributes:
          Map.put(
            LiveforgeWeb.NavigationComponents.attributes("command_palette", "dialog"),
            :id,
            "dialog-palette"
          )
      }
    ]
end
