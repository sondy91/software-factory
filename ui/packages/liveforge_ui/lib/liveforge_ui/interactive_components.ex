defmodule LiveforgeUI.InteractiveComponents do
  @moduledoc "Reusable, caller-owned interactive surfaces. IDs must be unique on the page."
  use Phoenix.Component
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:class, :any, default: nil)
  attr(:disabled, :boolean, default: false)
  slot(:trigger, required: true)
  slot(:title, required: true)
  slot(:inner_block, required: true)
  slot(:footer)

  def dialog(assigns) do
    ~H"""
    <button type="button" disabled={@disabled} class="interactive-trigger" aria-haspopup="dialog" aria-controls={@id} phx-click={JS.dispatch("pc:alert-dialog-open", to: "##{@id}")}>{render_slot(@trigger)}</button>
    <dialog id={@id} class={["interactive-dialog", @class]} aria-modal="true" aria-labelledby={@id <> "-title"} phx-hook="PetalAlertDialog">
      <header class="interactive-dialog__header">
        <h2 id={@id <> "-title"}>{render_slot(@title)}</h2>
        <button type="button" class="interactive-close" aria-label="Close dialog" data-pc-alert-dialog-cancel data-pc-alert-dialog-close>×</button>
      </header>
      <div class="interactive-dialog__body">{render_slot(@inner_block)}</div>
      <footer :if={@footer != []} class="interactive-dialog__footer">{render_slot(@footer)}</footer>
    </dialog>
    """
  end

  @doc "Dispatch a close intent from a caller-owned dialog action."
  def close_dialog(id), do: JS.dispatch("pc:alert-dialog-close", to: "##{id}")

  attr(:id, :string, required: true)
  attr(:class, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  slot(:trigger, required: true)
  slot(:inner_block, required: true)

  def dropdown_menu(assigns) do
    ~H"""
    <div id={@id} class={["interactive-menu", @class]} phx-hook="DropdownMenu" data-pc-context-menu-panel={@id <> "-menu"}>
      <button type="button" disabled={@disabled} id={@id <> "-trigger"} class="pc-context-menu__trigger interactive-trigger" aria-haspopup="menu" aria-expanded="false" aria-controls={@id <> "-menu"}>{render_slot(@trigger)}</button>
      <div id={@id <> "-menu"} popover="manual" role="menu" aria-labelledby={@id <> "-trigger"} aria-orientation="vertical" tabindex="-1" class="pc-context-menu__panel interactive-menu__panel">{render_slot(@inner_block)}</div>
    </div>
    """
  end

  attr(:disabled, :boolean, default: false)
  attr(:class, :string, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def dropdown_menu_item(assigns) do
    ~H"""
    <button type="button" role="menuitem" tabindex="-1" data-pc-context-menu-item disabled={@disabled} aria-disabled={to_string(@disabled)} class={["pc-context-menu__item", "interactive-menu__item", @class]} {@rest}>{render_slot(@inner_block)}</button>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true, doc: "Accessible name for the panel")

  attr(:labelledby, :string, default: nil, doc: "Optional visible heading ID for the panel")

  attr(:placement, :string,
    default: "bottom-start",
    values:
      ~w(top top-start top-end bottom bottom-start bottom-end left left-start left-end right right-start right-end)
  )

  attr(:class, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  slot(:trigger, required: true)
  slot(:inner_block, required: true)

  def popover(assigns) do
    ~H"""
    <div class="interactive-popover">
      <button type="button" disabled={@disabled} class="interactive-trigger" popovertarget={@id} aria-haspopup="dialog" aria-controls={@id}>{render_slot(@trigger)}</button>
      <div id={@id} popover="auto" role="dialog" aria-labelledby={@labelledby} aria-label={unless @labelledby, do: @label} phx-hook="PetalPopover" data-placement={@placement} class={["interactive-popover__panel", @class]}>{render_slot(@inner_block)}</div>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:placement, :string, default: "top", values: ~w(top bottom left right))
  attr(:disabled, :boolean, default: false)
  slot(:trigger, required: true)

  def tooltip(assigns) do
    ~H"""
    <span id={@id <> "-wrapper"} class="pc-tooltip group/pc-tooltip interactive-tooltip" phx-hook="Tooltip">
      <button type="button" disabled={@disabled} class="interactive-trigger" aria-describedby={@id}>{render_slot(@trigger)}</button>
      <span id={@id} role="tooltip" class={["pc-tooltip__content", "pc-tooltip__content--#{@placement}"]}>{@label}</span>
    </span>
    """
  end
end
