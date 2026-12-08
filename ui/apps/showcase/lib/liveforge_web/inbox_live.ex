defmodule LiveforgeWeb.InboxLive do
  @moduledoc "Operator attention queue using illustrative local data."
  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.DirectoryComponents, only: [factory_shell: 1]
  import LiveforgeWeb.InboxComponents
  alias Liveforge.Inbox

  def mount(_, _, socket), do: {:ok, assign(socket, entries: Inbox.entries())}

  def handle_params(params, _, socket),
    do: {:noreply, assign(socket, filter: Inbox.filter(params["filter"]))}

  def render(assigns) do
    ~H"""
    <.factory_shell current={:inbox} title="Inbox" subtitle="Find work that needs operator attention.">
      <p class="inbox-note">Sample attention items from the factory preview. Review requests and take available actions in their sessions.</p>
      <.operator_inbox id="factory-inbox" entries={@entries} filter={@filter} />
    </.factory_shell>
    """
  end
end
