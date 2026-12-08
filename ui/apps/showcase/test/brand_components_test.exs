defmodule LiveforgeUI.BrandComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias LiveforgeUI.BrandComponents, as: Brand

  test "fields connect labels, help and errors to native inputs" do
    html =
      render_component(&Brand.form_field/1, %{
        id: "email",
        name: "email",
        label: "Email",
        type: "email",
        help: "Use your work address",
        error: "Enter an email"
      })

    assert html =~ ~s(for="email")
    assert html =~ ~s(id="email")
    assert html =~ ~s(aria-describedby="email-help email-error")
    assert html =~ ~s(aria-invalid="true")
    assert html =~ ~s(type="email")
  end

  test "password is empty by default and can be readonly" do
    html =
      render_component(&Brand.form_field/1, %{
        id: "password",
        name: "password",
        label: "Password",
        type: "password",
        readonly: true
      })

    assert html =~ ~s(type="password")
    assert html =~ "readonly"
    refute html =~ "PetalPasswordToggle"
  end

  test "logo names and decorative state do not create SVG ids" do
    first = render_component(&Brand.brand_logo/1, %{id: "logo-one", variant: "mark"})

    second =
      render_component(&Brand.brand_logo/1, %{id: "logo-two", variant: "mark", decorative: true})

    assert first =~ "Workspace"
    assert second =~ ~s(aria-hidden="true")
    refute second =~ "Software Factory"
    assert length(Regex.scan(~r/\bid="/, first <> second)) == 2
  end

  test "loading announces a single label and reduced motion is supported" do
    html = render_component(&Brand.loading_indicator/1, %{id: "loading", variant: "brand"})
    assert html =~ ~s(role="status")
    assert length(Regex.scan(~r/Loading…/, html)) == 1
    css = File.read!("../../packages/liveforge_ui/assets/css/brand.css")
    assert css =~ "prefers-reduced-motion: reduce"
    assert css =~ "animation: none"
  end

  test "logo uses the caller name for the wordmark and accessible mark" do
    for variant <- ["lockup", "mark"] do
      html =
        render_component(&Brand.brand_logo/1, %{
          id: "custom-logo",
          variant: variant,
          name: "Acme <Forge>"
        })

      assert html =~ "Acme &lt;Forge&gt;"
      refute html =~ "Software Factory"
      refute html =~ "Darkhold"
    end
  end

  test "login forwards a caller brand name to its logo and instance copy" do
    html =
      render_component(&LiveforgeWeb.LoginComponents.login_form/1, %{
        id: "custom-login",
        state: Liveforge.LoginPreview.initial(),
        brand_name: "Acme <Forge>"
      })

    assert html =~ "Acme &lt;Forge&gt; instance"
    assert html =~ "Sign in to your Acme &lt;Forge&gt; instance."
    refute html =~ "Software Factory"
    refute html =~ "Darkhold"
  end

  test "button disables itself while busy" do
    html =
      render_component(&Brand.shared_button/1, %{
        loading: true,
        inner_block: [%{inner_block: fn _, _ -> "Continue" end}]
      })

    assert html =~ "disabled"
    assert html =~ ~s(aria-busy="true")
    assert html =~ "Continue"
  end
end
