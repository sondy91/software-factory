defmodule Liveforge.LoginPreviewTest do
  use ExUnit.Case, async: true
  alias Liveforge.LoginPreview

  test "only known actions in the current context start a preview" do
    state = LoginPreview.initial()

    assert LoginPreview.transition(state, %{"action" => "credentials", "context_token" => "stale"}) ==
             state

    assert LoginPreview.transition(state, %{
             "action" => "unknown",
             "context_token" => state.context_token
           }) == state

    loading =
      LoginPreview.transition(state, %{
        "action" => "credentials",
        "context_token" => state.context_token,
        "password" => "discard me"
      })

    assert loading.status == :loading
    refute Map.has_key?(loading, "password")

    assert LoginPreview.complete(loading).notice ==
             "Preview only. No authentication service is configured."
  end

  test "disabled state does not start" do
    state = LoginPreview.initial("disabled")

    assert LoginPreview.transition(state, %{
             "action" => "sso",
             "context_token" => state.context_token
           }) == state
  end
end
