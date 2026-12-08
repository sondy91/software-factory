defmodule Liveforge.Stories.AiWorkbench do
  use PhoenixStorybook.Story, :example

  def doc,
    do:
      "Ten AI patterns with isolated diagnostics, citations, checkpoints and local prompt receipts. No harness is connected."

  @impl true
  def mount(params, session, socket),
    do: LiveforgeWeb.WorkbenchLive.mount(params, session, socket)

  @impl true
  def handle_event(event, params, socket),
    do: LiveforgeWeb.WorkbenchLive.handle_event(event, params, socket)

  @impl true
  def handle_info(message, socket), do: LiveforgeWeb.WorkbenchLive.handle_info(message, socket)

  @impl true
  def render(assigns), do: LiveforgeWeb.WorkbenchLive.render_content(assigns)
end
