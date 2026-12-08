defmodule Liveforge.Stories.Suggestions do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.TurnComponents.suggestions/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default disabled empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.Turns.attributes("suggestions", variant),
            :id,
            "suggestions-#{variant}"
          )
      }
    end
  end
end
