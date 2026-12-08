defmodule Liveforge.Stories.MessageActions do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.MessageActionComponents.message_actions/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for name <- ~w(default operator long unavailable empty),
        do: %Variation{
          id: String.to_atom(name),
          attributes: Liveforge.MessageActions.fixture(name)
        }
  end
end
