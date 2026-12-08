defmodule Liveforge.Stories.TaskQueue do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.DeliveryComponents.task_queue/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default filtered empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes:
          Map.put(
            Liveforge.Delivery.attributes("task_queue", variant),
            :id,
            "story-task-#{variant}"
          )
      }
    end
  end
end
