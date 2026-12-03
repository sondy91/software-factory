defmodule Liveforge.Stories.InlineCitation do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.EvidenceComponents.inline_citation/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default missing empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Evidence.attributes("inline_citation", variant)
      }
    end
  end
end
