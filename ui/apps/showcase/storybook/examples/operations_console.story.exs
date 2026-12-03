defmodule Liveforge.Stories.OperationsConsole do
  use PhoenixStorybook.Story, :example
  import LiveforgeWeb.Components

  def doc,
    do:
      "A task and tool composition. Open / for the full seven-component operations console and simulation."

  @impl true
  def mount(_, _, socket), do: {:ok, socket}
  @impl true
  def render(assigns) do
    ~H"""
    <div class="stack"><p class="muted">Task and verification composition. <a href="/">Open the full operations console ↗</a></p><.agent_card id="storybook-task" title="Fix token refresh expiry handling" issue="SF-142" worker="Wraith-01" progress={42}/><.tool_panel id="storybook-tool" name="Verification" command="mix test"><p>12 sample tests passed</p></.tool_panel></div>
    """
  end
end
