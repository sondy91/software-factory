defmodule Liveforge.Stories.FactoryWorkspace do
  use PhoenixStorybook.Story, :example

  def doc,
    do:
      "Factory components composed into an interactive sample workspace. Settings and notifications are isolated to this example."

  @impl true
  def mount(params, session, socket), do: LiveforgeWeb.FactoryLive.mount(params, session, socket)
  @impl true
  def handle_event(event, params, socket),
    do: LiveforgeWeb.FactoryLive.handle_event(event, params, socket)

  @impl true
  def render(assigns), do: LiveforgeWeb.FactoryLive.render_content(assigns)
end
