defmodule Liveforge.Stories.TasksScreen do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation

  def function, do: &LiveforgeWeb.DirectorySpecimens.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default board) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "tasks_screen", variant: variant}}
    end
  end
end
