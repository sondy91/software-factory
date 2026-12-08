defmodule LiveforgeWeb.LoginComponents do
  @moduledoc "Reusable sample-only login composition."
  use Phoenix.Component
  import LiveforgeUI.BrandComponents
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:on_event, :string, default: "login_preview")

  attr(:brand_name, :string, default: "Software Factory")

  def login_form(assigns) do
    ~H"""
    <section id={@id} class="login-card petal-scope" aria-labelledby={"#{@id}-title"}>
      <.brand_logo id={"#{@id}-logo"} variant="lockup" mark="monogram" size="md" name={@brand_name} />
      <div class="login-card-heading">
        <p class="login-eyebrow">{@brand_name} instance</p>
        <h2 id={"#{@id}-title"}>Welcome back</h2>
        <p>Sign in to your {@brand_name} instance.</p>
      </div>
      <div class="login-form" role="group" aria-label="Sample sign-in fields">
        <div :if={@state.variant != "sso"} class="login-credentials">
        <.form_field id={"#{@id}-email"} label="Email address" name="email" type="email" value="operator@example.com" readonly={true} autocomplete="off" />
        <.form_field id={"#{@id}-password"} label="Password" name="password" type="password" value="preview-only" readonly={true} autocomplete="off" error={@state.error} />
        <p class="login-forgot">Password recovery is unavailable in this preview.</p>
        <.shared_button type="button" variant="primary" size="lg" loading={@state.status == :loading} disabled={@state.status == :loading or @state.variant == "disabled"} phx-click={JS.push(@on_event, value: %{action: "credentials", context_token: @state.context_token})}>Sign in</.shared_button>
        </div>
        <p :if={@state.status == :loading} role="status" class="login-busy">Preparing sign-in preview…</p>
        <div :if={@state.variant != "sso"} class="login-divider"><span>or continue with</span></div>
        <.shared_button type="button" variant="outline" size="lg" disabled={@state.status == :loading or @state.variant == "disabled"} phx-click={JS.push(@on_event, value: %{action: "sso", context_token: @state.context_token})}>{if @state.variant == "sso", do: "Continue with SSO", else: "Single sign-on"}</.shared_button>
      </div>
      <p :if={@state.notice} class="login-result" role="status">{@state.notice}</p>
      <p class="login-preview-notice">UI preview · Sample fields are read-only. No authentication is configured.</p>
    </section>
    """
  end
end
