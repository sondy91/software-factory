defmodule Liveforge.Stories.PetalIntegration do
  use PhoenixStorybook.Story, :example
  import LiveforgeWeb.FoundationComponents
  import LiveforgeWeb.Components

  def doc,
    do:
      "Interactive integration of the free MIT Petal package: profiles, buttons, native alert dialog, tool call, and bounded chat. No external execution."

  @impl true
  def mount(_, _, socket),
    do:
      {:ok,
       assign(socket,
         foundation_model: "auto",
         foundation_notice: "Choose a profile to try the shared controls.",
         messages: [%{role: "Wraith-01", text: "Ready to inspect the token refresh regression."}]
       )}

  @impl true
  def handle_event("message", params, socket),
    do: LiveforgeWeb.ConsoleLive.handle_event("message", params, socket)

  def handle_event(event, params, socket), do: handle_demo_event(event, params, socket)

  @impl true
  def render(assigns) do
    ~H"""
    <div class="stack"><.foundation_controls id="storybook-petal" model={@foundation_model} notice={@foundation_notice}/><.chat_thread id="storybook-petal-chat" messages={@messages}/></div>
    """
  end
end
