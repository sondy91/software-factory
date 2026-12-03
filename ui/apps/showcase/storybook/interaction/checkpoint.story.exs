defmodule Liveforge.Stories.Checkpoint do
  use PhoenixStorybook.Story, :component
  def function, do: &LiveforgeWeb.TurnComponents.checkpoint/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default restored readonly empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(Liveforge.Turns.attributes("checkpoint", variant), :id, "checkpoint-#{variant}")
      }
    end
  end
end
