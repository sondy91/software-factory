defmodule Liveforge.LoginPreview do
  @moduledoc "Isolated, sample-only state for the login composition."
  @notice "Preview only. No authentication service is configured."

  def initial(variant \\ "default") do
    variant = if variant in ~w(default invalid loading sso disabled), do: variant, else: "default"

    %{
      variant: variant,
      status: if(variant == "loading", do: :loading, else: :idle),
      error: if(variant == "invalid", do: "This is an example error message.", else: nil),
      notice: nil,
      context_token: Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
    }
  end

  def transition(state, %{"action" => action, "context_token" => token})
      when action in ~w(credentials sso) do
    if token == state.context_token and state.status != :loading and state.variant != "disabled" and
         not (state.variant == "sso" and action == "credentials") do
      %{state | status: :loading, error: nil, notice: nil}
    else
      state
    end
  end

  def transition(state, _), do: state
  def complete(%{status: :loading} = state), do: %{state | status: :idle, notice: @notice}
  def complete(state), do: state
end
