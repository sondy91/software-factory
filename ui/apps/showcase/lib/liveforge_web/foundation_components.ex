defmodule LiveforgeWeb.FoundationComponents do
  @moduledoc "Petal-backed controls with caller-owned state. Public MIT components only."
  use Phoenix.Component
  import LiveforgeUI.ControlPrimitives, only: [alert_dialog: 1]
  alias Phoenix.LiveView.JS
  alias PetalComponents.{Button, Input, AlertDialog, Chat}

  attr(:id, :string, required: true)
  attr(:disabled, :boolean, default: false)
  attr(:model, :string, default: "auto")
  attr(:notice, :string, default: "Choose an execution profile or inspect the configuration.")

  def foundation_controls(assigns) do
    ~H"""
    <section id={@id} class="petal-scope foundation-grid" aria-label="Petal foundation controls">
      <div><span class="eyebrow">PETAL COMPONENTS · MIT</span><h3>Shared controls, one neutral theme</h3><p class="muted">These are upstream Petal components rendered inside our token system. The actions below change demo UI state only.</p></div>
      <div class="actions">
        <Button.button disabled={@disabled} phx-click="foundation_check">Run sample check</Button.button>
        <Button.button disabled={@disabled} variant="outline" phx-click={AlertDialog.open_alert_dialog("#{@id}-dialog")}>Inspect configuration</Button.button>
        <Button.button disabled={true}>Unavailable</Button.button>
        <Button.button loading={true} disabled={true}>Checking</Button.button>
      </div>
      <form class="foundation-field" phx-change="foundation_model">
        <label for={"#{@id}-profile"}>Execution profile</label>
        <Input.input type="select" class="pc-select" id={"#{@id}-profile"} name="profile" value={@model} options={[{"Automatic", "auto"}, {"Fast feedback", "fast"}, {"Deep review", "deep"}]} disabled={@disabled} />
      </form>
      <p id={"#{@id}-notice"} class="foundation-notice" role="status">{@notice}</p>
      <Chat.tool_call name="read_file" state={:complete} duration="42 ms" input={~s({"path":"lib/auth/token.ex"})} output="Inspected the refresh-token expiry guard. No files were changed." />
      <.alert_dialog id={"#{@id}-dialog"} title="Use this execution profile?" description={"Selected profile: #{@model}. This confirms a local preview setting and does not start an agent."} confirm_label="Use profile" on_confirm={JS.push("foundation_confirm")} on_cancel={JS.push("foundation_cancel")} />
    </section>
    """
  end

  def handle_demo_event("foundation_model", %{"profile" => profile}, socket)
      when profile in ~w(auto fast deep),
      do:
        {:noreply,
         assign(socket,
           foundation_model: profile,
           foundation_notice: "Profile changed to #{profile}."
         )}

  def handle_demo_event("foundation_check", _, socket),
    do:
      {:noreply,
       assign(
         socket,
         :foundation_notice,
         "Sample check completed. No agent or shell command was executed."
       )}

  def handle_demo_event("foundation_confirm", _, socket),
    do:
      {:noreply,
       assign(
         socket,
         :foundation_notice,
         "Preview profile confirmed: #{socket.assigns.foundation_model}."
       )}

  def handle_demo_event("foundation_cancel", _, socket),
    do: {:noreply, assign(socket, :foundation_notice, "Configuration preview cancelled.")}

  def handle_demo_event(_, _, socket), do: {:noreply, socket}
end
