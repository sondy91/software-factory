defmodule LiveforgeWeb.ResponseIntegration do
  @moduledoc "One PubSub subscription and latest-snapshot recovery for the shared demo response."
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [connected?: 1]
  alias Liveforge.ResponseDemo

  def mount(socket, follow \\ false) do
    if connected?(socket) do
      # Idempotent when a native Storybook host reuses its process for an example.
      Phoenix.PubSub.unsubscribe(Liveforge.PubSub, ResponseDemo.topic())
      Phoenix.PubSub.subscribe(Liveforge.PubSub, ResponseDemo.topic())
    end

    attach(socket, follow)
  end

  def attach(socket, follow) do
    if follow == true and connected?(socket) do
      socket |> assign(:response_follow_demo, true) |> snapshot()
    else
      assign(socket, :response_follow_demo, false)
    end
  end

  def action(socket, %{"action" => action}) when action in ~w(start pause resume reset) do
    # Only the action name crosses this boundary; no client text, cursor, or state.
    ResponseDemo.act(action)
    {:noreply, socket |> assign(:response_follow_demo, true) |> snapshot()}
  end

  def action(socket, _), do: {:noreply, socket}

  def refresh(socket) do
    if Map.get(socket.assigns, :response_follow_demo, false),
      do: snapshot(socket),
      else: socket
  end

  defp snapshot(socket),
    do: assign(socket, :workbench_response, %{state: ResponseDemo.snapshot()})
end
