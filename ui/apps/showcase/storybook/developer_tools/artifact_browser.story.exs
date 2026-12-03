defmodule Liveforge.Stories.ArtifactBrowser do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.ArtifactComponents.artifact_browser/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default empty failed unknown) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Artifacts.attributes("artifact_browser", variant)
      }
    end
  end
end
