defmodule Liveforge.Stories.WorkerIdentity do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation

  def function, do: &LiveforgeWeb.DirectorySpecimens.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default compact) do
      %Variation{
        id: String.to_atom(variant),
        attributes: %{name: "worker_identity", variant: variant}
      }
    end
  end
end
