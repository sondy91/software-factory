defmodule Liveforge.Stories.LoginScreen do
  use PhoenixStorybook.Story, :example
  def doc, do: "A sample-only login composition. No authentication is configured."
  @impl true
  def mount(params, session, socket), do: LiveforgeWeb.LoginLive.mount(params, session, socket)

  @impl true
  def handle_event(event, params, socket),
    do: LiveforgeWeb.LoginLive.handle_event(event, params, socket)

  @impl true
  def handle_info(message, socket), do: LiveforgeWeb.LoginLive.handle_info(message, socket)
  @impl true
  def render(assigns), do: LiveforgeWeb.LoginLive.render_content(assigns)
end
