defmodule Liveforge.Stories.SettingRow do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation

  def function, do: &LiveforgeWeb.DirectorySpecimens.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default) do
      %Variation{
        id: String.to_atom(variant),
        attributes: %{name: "setting_row", variant: variant}
      }
    end
  end
end
