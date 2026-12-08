defmodule Liveforge.Stories.PromptInput do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PromptComponents.prompt_input/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default filled readonly disconnected) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Prompt.attributes("prompt_input", variant)
      }
    end
  end
end
