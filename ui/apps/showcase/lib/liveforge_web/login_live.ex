defmodule LiveforgeWeb.LoginLive do
  @moduledoc "Interactive, isolated login preview."
  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.LoginComponents
  import LiveforgeUI.ThemeComponents
  alias Liveforge.LoginPreview

  def mount(_, _, socket), do: {:ok, load(socket)}
  def handle_event(event, params, socket), do: event(socket, event, params)
  def handle_info(message, socket), do: info(socket, message)

  def load(socket, variant \\ "default") do
    assign(socket, login_preview: LoginPreview.initial(variant), login_preview_tick: make_ref())
  end

  def event(socket, "login_preview", params) when is_map(params) do
    state = socket.assigns[:login_preview]

    if state do
      next = LoginPreview.transition(state, Map.take(params, ["action", "context_token"]))

      if next != state do
        tick = make_ref()

        if connected?(socket),
          do:
            Process.send_after(self(), {:login_preview_complete, state.context_token, tick}, 500)

        {:noreply, assign(socket, login_preview: next, login_preview_tick: tick)}
      else
        {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  def event(socket, _, _), do: {:noreply, socket}

  def info(socket, {:login_preview_complete, context, tick}) do
    state = socket.assigns[:login_preview]

    if state && state.context_token == context && socket.assigns[:login_preview_tick] == tick do
      {:noreply, assign(socket, :login_preview, LoginPreview.complete(state))}
    else
      {:noreply, socket}
    end
  end

  def info(socket, _), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <div id="workspace" class="workspace liveforge-ui" phx-hook="Workspace" data-theme="dark" data-accent="neutral">
      <header class="login-topbar"><nav aria-label="Main navigation"><a href="/factory">Factory</a> <a href="/gallery">Catalog</a></nav><.theme_picker id="login-theme" /><button type="button" data-theme-toggle aria-label="Toggle light or dark theme">Theme</button><span id="connection" role="status" aria-live="polite"></span></header>
      <main id="main"><.render_content login_preview={@login_preview} /></main>
    </div>
    """
  end

  def render_content(assigns) do
    ~H"""
    <div class="login-screen">
      <section class="login-hero" aria-labelledby="login-hero-title">
        <div class="login-hero-copy"><p class="login-eyebrow">THE SOFTWARE FACTORY</p><h1 id="login-hero-title">Your software factory, under your control.</h1><p>A focused workspace for building what comes next.</p></div>
        <svg class="login-fortress" viewBox="0 0 640 350" fill="none" aria-hidden="true"><path d="M0 310h640M35 310v-46h54v-30h28v30h39v-80h35v-42h27v42h35v126m-57 0v-75m-98 75v-24m159 24V150l62-66 62 66v160m-105-150h86m-62 150v-93h38v93m82 0V184h35v-42h27v42h35v80h39v-30h28v30h54v46M319 84V39m-24 21h48M0 330h640" stroke="currentColor" stroke-width="2"/><path d="M255 310V150l64-66 62 66v160M301 310v-93h38v93" fill="currentColor" opacity=".12"/></svg>
        <p class="login-hero-footer">SOFTWARE FACTORY <span> / </span> BUILT FOR THE WORK AHEAD</p>
      </section>
      <div class="login-panel"><.login_form id="login-preview" state={@login_preview} /></div>
    </div>
    """
  end
end
