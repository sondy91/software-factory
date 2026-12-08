defmodule Liveforge.Stories.SessionObservation do
  use PhoenixStorybook.Story, :example

  def doc,
    do:
      "One read-only fixture attempt with shared conversation/activity/output identity. Reset then Play for local replay; no harness executes."

  @impl true
  def mount(_, _, socket), do: {:ok, LiveforgeWeb.ObservationLive.load(socket, "sf-142")}

  @impl true
  def handle_event(event, params, socket),
    do: LiveforgeWeb.ObservationLive.event(socket, event, params)

  @impl true
  def handle_info(message, socket), do: LiveforgeWeb.ObservationLive.info(socket, message)
  @impl true
  def render(assigns), do: LiveforgeWeb.ObservationLive.render_content(assigns)
end
