defmodule Liveforge.Stories.OperatorInbox do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation

  def function, do: &LiveforgeWeb.DeliverySpecimens.specimen/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default empty) do
      %Variation{id: String.to_atom(variant), attributes: %{name: "operator_inbox", variant: variant}}
    end
  end
end
