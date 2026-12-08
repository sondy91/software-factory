defmodule Liveforge.Stories.AdvancedForms do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.NavigationComponents.advanced_forms/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations,
    do: [
      %Variation{
        id: :default,
        attributes: LiveforgeWeb.NavigationComponents.attributes("advanced_forms", "default")
      },
      %Variation{
        id: :invalid,
        attributes:
          Map.put(
            LiveforgeWeb.NavigationComponents.attributes("advanced_forms", "invalid"),
            :id,
            "invalid-settings"
          )
      },
      %Variation{
        id: :readonly,
        attributes:
          Map.put(
            LiveforgeWeb.NavigationComponents.attributes("advanced_forms", "readonly"),
            :id,
            "readonly-settings"
          )
      }
    ]
end
