defmodule Liveforge.Stories.SessionInterventions do
  use PhoenixStorybook.Story, :example
  import LiveforgeWeb.ControlComponents
  alias Liveforge.SessionControlState
  alias PetalComponents.Input

  def doc,
    do:
      "Interactive isolated session-control simulation. Cancel, retry, queue instructions and answer a scoped permission request. No agent/tool execution."

  @impl true
  def mount(_, _, socket),
    do:
      {:ok,
       assign(socket,
         control_state: SessionControlState.fixture("awaiting"),
         control_feedback: "",
         demo_variant: "awaiting"
       )}

  @impl true
  def handle_event("session_control", params, socket), do: local_event(socket, params)

  def handle_event("demo_variant", %{"variant" => variant}, socket)
      when variant in ~w(running awaiting failed cancelled complete disconnected read_only) do
    {:noreply,
     socket
     |> Phoenix.LiveView.push_event("controls:invalidate", %{
       id: socket.assigns.control_state.session_id
     })
     |> assign(
       control_state: SessionControlState.fixture(variant),
       control_feedback: "",
       demo_variant: variant
     )}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}
  @impl true
  def render(assigns) do
    ~H"""
    <div class="stack"><form class="petal-scope foundation-field" phx-change="demo_variant"><label for="intervention-demo-variant">Starting session state</label><Input.input id="intervention-demo-variant" type="select" class="pc-select" name="variant" value={@demo_variant} options={Enum.map(~w(running awaiting failed cancelled complete disconnected read_only), &{String.replace(&1, "_", " "), &1})}/></form><.session_controls id="storybook-controls" state={@control_state} feedback={@control_feedback}/></div>
    """
  end
end
