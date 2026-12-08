defmodule Liveforge.Stories.Sources do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.EvidenceComponents.sources/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default selected empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Evidence.attributes("sources", variant)
      }
    end
  end
end
