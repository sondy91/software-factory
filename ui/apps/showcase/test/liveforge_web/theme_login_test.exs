defmodule LiveforgeUI.ThemeLoginTest do
  use ExUnit.Case, async: false
  alias LiveforgeWeb.{LoginLive, CatalogLive}

  defp socket(connected \\ false) do
    %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}},
      transport_pid: if(connected, do: self()),
      private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }
  end

  defp params(s, action),
    do: %{"action" => action, "context_token" => s.assigns.login_preview.context_token}

  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  test "every application shell exposes the same neutral-default eight palettes" do
    for path <- [
          "/",
          "/factory",
          "/gallery",
          "/sessions",
          "/workbench",
          "/sessions/sf-142/observe",
          "/login"
        ] do
      conn = response(path)
      assert conn.status == 200
      assert conn.resp_body =~ ~s(data-accent="neutral")
      assert conn.resp_body =~ ~s(phx-hook="ThemePicker")

      for key <- LiveforgeUI.Theme.keys(),
          do: assert(conn.resp_body =~ ~s(value="#{key}"), path <> key)
    end
  end

  test "login reuses scoped Petal controls and sends no credential form" do
    html = response("/login").resp_body
    assert html =~ "login-card petal-scope"
    assert html =~ "pc-text-input" and html =~ "pc-button--primary"
    assert html =~ "Software Factory"
    refute html =~ "Darkhold"
    refute html =~ "darkhold"
    assert html =~ "readonly"
    assert html =~ "Sample fields are read-only"
    refute html =~ "<form"
    refute html =~ "phx-submit"
    assert html =~ ~s(type="button")
    ids = Regex.scan(~r/\sid="([^"]+)"/, html) |> Enum.map(&List.last/1)
    assert length(ids) == length(Enum.uniq(ids))
  end

  test "preview loader completes via its bounded timer and never stores credential parameters" do
    s = LoginLive.load(socket(true))

    data =
      params(s, "credentials")
      |> Map.merge(%{"email" => "private@example.invalid", "password" => "discard me"})

    {:noreply, busy} = LoginLive.event(s, "login_preview", data)
    assert busy.assigns.login_preview.status == :loading
    refute inspect(busy.assigns) =~ "private@example.invalid"
    refute inspect(busy.assigns) =~ "discard me"
    assert_receive {:login_preview_complete, context, tick} = message, 900
    assert context == s.assigns.login_preview.context_token
    assert tick == busy.assigns.login_preview_tick
    {:noreply, complete} = LoginLive.info(busy, message)
    assert complete.assigns.login_preview.status == :idle
    assert complete.assigns.login_preview.notice =~ "No authentication service"
  end

  test "old preview timers and actions are rejected after gallery or context replacement" do
    first = LoginLive.load(socket())
    {:noreply, busy} = LoginLive.event(first, "login_preview", params(first, "sso"))

    old =
      {:login_preview_complete, first.assigns.login_preview.context_token,
       busy.assigns.login_preview_tick}

    next = LoginLive.load(busy)
    {:noreply, ignored} = LoginLive.info(next, old)
    assert ignored.assigns == next.assigns
    {:noreply, ignored} = LoginLive.event(next, "login_preview", params(first, "credentials"))
    assert ignored.assigns == next.assigns
    {:ok, catalog} = CatalogLive.mount(%{}, %{}, socket())
    {:noreply, away} = CatalogLive.handle_params(%{"id" => "agent_card"}, "", catalog)

    {:noreply, same} =
      CatalogLive.handle_event("login_preview", params(away, "credentials"), away)

    assert same.assigns == away.assigns
  end

  test "SSO-only and disabled fixtures enforce the controls they expose" do
    sso = LoginLive.load(socket(), "sso")
    {:noreply, rejected} = LoginLive.event(sso, "login_preview", params(sso, "credentials"))
    assert rejected.assigns == sso.assigns
    {:noreply, busy} = LoginLive.event(sso, "login_preview", params(sso, "sso"))
    assert busy.assigns.login_preview.status == :loading
    disabled = LoginLive.load(socket(), "disabled")
    {:noreply, same} = LoginLive.event(disabled, "login_preview", params(disabled, "sso"))
    assert same.assigns == disabled.assigns
    html = response("/gallery/login_form?variant=sso").resp_body
    assert html =~ "Continue with SSO"
    refute html =~ ~s(id="specimen-login-password")
  end

  test "shared inputs accept parent attributes and the login native example uses the same owner" do
    require Phoenix.LiveViewTest

    html =
      Phoenix.LiveViewTest.render_component(&LiveforgeUI.BrandComponents.form_field/1,
        id: "demo-email",
        name: "email",
        label: "Email",
        type: "email",
        maxlength: 100,
        autocomplete: "email"
      )

    assert html =~ ~s(maxlength="100")
    assert html =~ ~s(autocomplete="email")
    {:ok, s} = Liveforge.Stories.LoginScreen.mount(%{}, %{}, socket())

    {:noreply, busy} =
      Liveforge.Stories.LoginScreen.handle_event("login_preview", params(s, "credentials"), s)

    assert busy.assigns.login_preview.status == :loading
  end
end
