defmodule Liveforge.Stories.TaskIntakeForm do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation

  def function, do: &LiveforgeWeb.DeliverySpecimens.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default linear) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "task_intake_form", variant: variant}}
    end
  end
end
