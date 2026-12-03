defmodule Liveforge.Stories.Attachments do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.PromptComponents.attachments/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default attachments readonly) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Prompt.attributes("attachments", variant)
      }
    end
  end
end
