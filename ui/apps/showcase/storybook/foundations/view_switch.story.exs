defmodule Liveforge.Stories.ViewSwitch do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation

  def function, do: &LiveforgeWeb.DirectorySpecimens.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default live) do
      %Variation{
        id: String.to_atom(variant),
        attributes: %{name: "view_switch", variant: variant}
      }
    end
  end
end
