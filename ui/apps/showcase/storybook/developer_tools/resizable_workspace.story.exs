defmodule Liveforge.Stories.ResizableWorkspace do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.WorkspaceComponents.resizable_workspace/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for {id, variant} <- [default: "default", vertical: "vertical", empty: "empty"] do
      %Variation{id: id, attributes: Liveforge.Workspace.fixture(variant)}
    end
  end
end
