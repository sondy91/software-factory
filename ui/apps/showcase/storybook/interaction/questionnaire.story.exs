defmodule Liveforge.Stories.Questionnaire do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.ClarificationComponents.questionnaire/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default invalid completed readonly empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.Clarifications.attributes("questionnaire", variant),
            :id,
            "questionnaire-#{variant}"
          )
      }
    end
  end
end
