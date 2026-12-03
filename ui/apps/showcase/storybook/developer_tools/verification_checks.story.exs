defmodule Liveforge.Stories.VerificationChecks do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.VerificationComponents.verification_checks/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    for variant <- ~w(default running failed passed empty) do
      %Variation{
        id: String.to_atom(variant),
        attributes: Liveforge.Verification.fixture("verification_checks", variant)
      }
    end
  end
end
