defmodule LiveforgeWeb.MessageActionComponents do
  @moduledoc "Message actions for a host that resolves and authorizes the selected message."
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias Liveforge.MessageActions

  attr(:id, :string, required: true)
  attr(:message, :map, default: nil)
  attr(:context_token, :string, default: nil)
  attr(:source_revision, :integer, default: 0)
  attr(:unavailable, :boolean, default: false)
  attr(:on_action, :string, default: "observe_message_action")

  def message_actions(assigns) do
    assigns = assign(assigns, :message, MessageActions.normalize(assigns.message))

    ~H"""
    <div id={@id} class="message-actions" phx-hook="MessageClipboard"
      data-message-id={@message && @message.id} data-context-token={@context_token}
      data-source-revision={@source_revision}>
      <div :if={@message && !@unavailable} role="group" aria-label="Message actions" class="message-actions__toolbar">
        <button type="button" data-copy-message>Copy message</button>
        <button type="button" phx-click={JS.push(@on_action, value: %{action: "inspect", event_id: @message.id, context_token: @context_token, source_revision: Integer.to_string(@source_revision)})}>Inspect</button>
        <button type="button" phx-click={JS.push(@on_action, value: %{action: "prepare", event_id: @message.id, context_token: @context_token, source_revision: Integer.to_string(@source_revision)})}>Prepare follow-up</button>
      </div>
      <details :if={@message} class="message-actions__manual"><summary>Select text manually</summary><textarea class="message-actions__source" data-message-source readonly aria-label="Message text for manual copying">{"\n" <> @message.text}</textarea></details>
      <p :if={@unavailable} class="message-actions__notice">Message actions are unavailable.</p>
      <p :if={!@message && !@unavailable} class="message-actions__notice">No message selected.</p>
      <p data-message-feedback role="status" aria-live="polite"></p>
    </div>
    """
  end
end
