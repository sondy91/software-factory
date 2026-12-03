defmodule LiveforgeWeb.SettingsComponents do
  @moduledoc "Reusable settings layout and integration status components. State belongs to the caller."
  use Phoenix.Component
  import LiveforgeUI.CardComponents, only: [card: 1]

  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:description, :string, default: nil)
  slot(:inner_block, required: true)

  def settings_section(assigns) do
    ~H"""
    <section id={@id} class="settings-section" aria-labelledby={"#{@id}-title"}>
      <div class="settings-section-heading"><h2 id={"#{@id}-title"}>{@title}</h2><p :if={@description}>{@description}</p></div>
      <.card class="settings-section-body" padding="none">{render_slot(@inner_block)}</.card>
    </section>
    """
  end

  attr(:title, :string, required: true)
  attr(:description, :string, default: nil)
  slot(:inner_block, required: true)

  def setting_row(assigns) do
    ~H"""
    <div class="setting-row"><div class="setting-row-copy"><h3>{@title}</h3><p :if={@description}>{@description}</p></div><div class="setting-row-control">{render_slot(@inner_block)}</div></div>
    """
  end

  attr(:name, :string, required: true)
  attr(:description, :string, required: true)
  attr(:status, :atom, default: :disconnected, values: [:connected, :disconnected, :attention])
  slot(:inner_block)

  def integration_status(assigns) do
    ~H"""
    <div class="settings-integration">
      <div class="integration-mark" aria-hidden="true">{String.first(@name)}</div>
      <div class="integration-copy"><strong>{@name}</strong><p>{@description}</p></div>
      <span class={["integration-status", "integration-status--#{@status}"]}><span aria-hidden="true">●</span> {status_label(@status)}</span>
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp status_label(:connected), do: "Connected"
  defp status_label(:disconnected), do: "Not connected"
  defp status_label(:attention), do: "Needs attention"
end
