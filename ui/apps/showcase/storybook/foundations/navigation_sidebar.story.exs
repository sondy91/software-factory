defmodule Liveforge.Stories.NavigationSidebar do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.OperationComponents.navigation_sidebar/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default compact empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes: %{
          id: "story-navigation-#{variant}",
          current_path: "/factory",
          variant: variant
        }
      }
    end
  end
end
