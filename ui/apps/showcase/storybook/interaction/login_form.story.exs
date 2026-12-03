defmodule Liveforge.Stories.LoginForm do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.LoginComponents.login_form/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default invalid loading sso disabled) do
      %Variation{
        id: String.to_atom(variant),
        attributes: %{id: "login-#{variant}", state: Liveforge.LoginPreview.initial(variant)}
      }
    end
  end
end
