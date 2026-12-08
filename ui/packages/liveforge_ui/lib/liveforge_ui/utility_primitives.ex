defmodule LiveforgeUI.UtilityPrimitives do
  @moduledoc "Caller-owned utility primitives. Petal supplies menu, command, tree, toast and resize behavior; IDs must be page-unique."
  use Phoenix.Component

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:open, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def collapsible(assigns) do
    ~H"""
    <details id={@id} open={@open} class={["foundation-collapsible", @class]} {@rest}><summary>{@label}</summary><div>{render_slot(@inner_block)}</div></details>
    """
  end

  attr(:id, :string, required: true)
  attr(:text, :string, required: true)
  attr(:label, :string, default: "Copy")
  attr(:disabled, :boolean, default: false)

  def copy_button(assigns) do
    ~H"""
    <div id={@id} phx-hook="CopyAction" class="foundation-copy"><textarea class="sr-only" tabindex="-1" aria-hidden="true" data-copy-source readonly>{@text}</textarea><button type="button" class="interactive-trigger" data-copy-action disabled={@disabled}>{@label}</button><span role="status" data-copy-status></span><textarea data-copy-fallback hidden readonly aria-label="Select this text and copy manually">{@text}</textarea></div>
    """
  end

  attr(:label, :string, default: nil)
  slot(:inner_block, required: true)

  def keycap(assigns) do
    ~H"""
    <kbd class="foundation-keycap" aria-label={@label}>{render_slot(@inner_block)}</kbd>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:value, :any, required: true)
  attr(:min, :any, default: 0)
  attr(:max, :any, default: 100)
  attr(:unit, :string, default: "%")

  def meter(assigns) do
    unless is_number(assigns.min) and is_number(assigns.max) and is_number(assigns.value) and
             assigns.max > assigns.min,
           do: raise(ArgumentError, "meter requires numeric value and max > min")

    assigns = assign(assigns, :bounded, assigns.value |> max(assigns.min) |> min(assigns.max))

    ~H"""
    <div class="foundation-meter"><label for={@id}>{@label}</label><meter id={@id} min={@min} max={@max} value={@bounded}>{@bounded}{@unit}</meter><span>{@bounded}{@unit}</span></div>
    """
  end

  attr(:datetime, DateTime, required: true)

  attr(:now, DateTime,
    required: true,
    doc: "Caller supplies clock; no per-component timer or hidden timezone conversion."
  )

  def relative_time(assigns) do
    seconds = DateTime.diff(assigns.now, assigns.datetime)

    {value, unit} =
      cond do
        abs(seconds) < 60 -> {abs(seconds), "second"}
        abs(seconds) < 3600 -> {div(abs(seconds), 60), "minute"}
        abs(seconds) < 86400 -> {div(abs(seconds), 3600), "hour"}
        true -> {div(abs(seconds), 86400), "day"}
      end

    text = "#{value} #{unit}#{if value == 1, do: "", else: "s"}"

    assigns =
      assign(assigns,
        iso: DateTime.to_iso8601(assigns.datetime),
        text: if(seconds < 0, do: "in " <> text, else: text <> " ago")
      )

    ~H"""
    <time datetime={@iso} title={@iso}>{@text}</time>
    """
  end

  attr(:pressed, :boolean, default: false)
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def toggle(assigns) do
    ~H"""
    <button type="button" class="foundation-toggle interactive-trigger" aria-pressed={to_string(@pressed)} disabled={@disabled} {@rest}>{render_slot(@inner_block)}</button>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:orientation, :string, default: "horizontal", values: ~w(horizontal vertical))
  slot(:inner_block, required: true)

  def toolbar(assigns) do
    ~H"""
    <div id={@id} class="foundation-toolbar" phx-hook="RovingToolbar" role="toolbar" aria-label={@label} aria-orientation={@orientation}>{render_slot(@inner_block)}</div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, default: "Navigation")
  slot(:header)
  slot(:inner_block, required: true)
  slot(:footer)

  def sidebar(assigns) do
    ~H"""
    <aside id={@id} class="foundation-sidebar"><header :if={@header != []}>{render_slot(@header)}</header><nav aria-label={@label}>{render_slot(@inner_block)}</nav><footer :if={@footer != []}>{render_slot(@footer)}</footer></aside>
    """
  end

  attr(:href, :string, required: true)
  attr(:active, :boolean, default: false)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def sidebar_link(assigns) do
    ~H"""
    <.link href={@href} aria-current={if @active, do: "page"} class="foundation-sidebar__link" {@rest}>{render_slot(@inner_block)}</.link>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, default: "Commands")
  attr(:placeholder, :string, default: "Search commands…")
  slot(:inner_block, required: true)

  def command_menu(assigns) do
    ~H"""
    <div class="petal-scope"><PetalComponents.Command.command id={@id}><PetalComponents.Command.command_input placeholder={@placeholder} aria-label={@label}/><PetalComponents.Command.command_list label={@label}>{render_slot(@inner_block)}</PetalComponents.Command.command_list><PetalComponents.Command.command_empty>No matching commands.</PetalComponents.Command.command_empty></PetalComponents.Command.command></div>
    """
  end

  attr(:value, :string, required: true)
  attr(:disabled, :boolean, default: false)
  attr(:href, :string, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def command_item(assigns) do
    ~H"""
    <PetalComponents.Command.command_item value={@value} disabled={@disabled} href={@href} {@rest}>{render_slot(@inner_block)}</PetalComponents.Command.command_item>
    """
  end

  attr(:id, :string, required: true)
  attr(:disabled, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:menu_class, :any, default: "interactive-menu__panel")
  slot(:trigger, required: true)
  slot(:inner_block, required: true)

  def context_menu(assigns) do
    ~H"""
    <div class="petal-scope"><PetalComponents.ContextMenu.context_menu id={@id} disabled={@disabled} class={@class} menu_class={@menu_class}><:trigger>{render_slot(@trigger)}</:trigger>{render_slot(@inner_block)}</PetalComponents.ContextMenu.context_menu></div>
    """
  end

  attr(:label, :string, required: true)
  attr(:href, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global)

  def menu_item(assigns) do
    ~H"""
    <PetalComponents.ContextMenu.context_menu_item label={@label} link_type={if @href, do: "a", else: "button"} to={@href} disabled={@disabled} {@rest}/>
    """
  end

  attr(:label, :string, required: true)
  attr(:checked, :boolean, default: false)
  attr(:kind, :string, default: "checkbox", values: ~w(checkbox radio))
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global)

  @doc "Controlled checkable menu item. Caller updates checked via phx-click; normal selection closes the menu."
  def menu_choice(assigns) do
    ~H"""
    <button type="button" role={"menuitem" <> @kind} aria-checked={to_string(@checked)} aria-disabled={to_string(@disabled)} disabled={@disabled} tabindex="-1" data-pc-context-menu-item class="pc-context-menu__item interactive-menu__item" {@rest}><span aria-hidden="true">{if @checked, do: "✓", else: "○"}</span> {@label}</button>
    """
  end

  def menu_separator(assigns) do
    ~H"""
    <PetalComponents.ContextMenu.context_menu_separator/>
    """
  end

  attr(:label, :string, required: true)
  slot(:inner_block, required: true)

  def menu_group(assigns) do
    ~H"""
    <div role="group" aria-label={@label}>{render_slot(@inner_block)}</div>
    """
  end

  attr(:id, :string, required: true)
  attr(:orientation, :string, default: "horizontal", values: ~w(horizontal vertical))
  attr(:on_resize, :string, default: nil)
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def split_group(assigns) do
    ~H"""
    <PetalComponents.Resizable.resizable_group id={@id} orientation={@orientation} on_resize={@on_resize} class={["foundation-split", @class]} {@rest}>{render_slot(@inner_block)}</PetalComponents.Resizable.resizable_group>
    """
  end

  attr(:id, :string, required: true)
  attr(:size, :integer, default: 50)
  attr(:min, :integer, default: 15)
  attr(:max, :integer, default: 85)
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def split_panel(assigns) do
    ~H"""
    <PetalComponents.Resizable.resizable_panel id={@id} default_size={@size} min_size={@min} max_size={@max} class={["foundation-split__panel", @class]} {@rest}>{render_slot(@inner_block)}</PetalComponents.Resizable.resizable_panel>
    """
  end

  attr(:id, :string, required: true)
  attr(:controls, :string, required: true)
  attr(:label, :string, required: true)
  attr(:orientation, :string, default: "horizontal", values: ~w(horizontal vertical))
  attr(:value, :integer, default: 50)
  attr(:min, :integer, default: 15)
  attr(:max, :integer, default: 85)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  def split_handle(assigns) do
    ~H"""
    <PetalComponents.Resizable.resizable_handle id={@id} controls={@controls} label={@label} orientation={@orientation} value_now={@value} value_min={@min} value_max={@max} class={@class} with_handle {@rest}/>
    """
  end

  attr(:id, :string, required: true)

  attr(:position, :string,
    default: "bottom-right",
    values: ~w(top-left top-center top-right bottom-left bottom-center bottom-right)
  )

  attr(:duration, :integer, default: 5000)
  attr(:flash, :map, default: %{})

  def toast_region(assigns) do
    ~H"""
    <div class="petal-scope"><PetalComponents.Toast.toast_group id={@id} position={@position} duration={@duration} flash={@flash}/></div>
    """
  end

  defdelegate notify(socket, kind, opts), to: PetalComponents.Toast, as: :send_toast

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:items, :list, required: true)
  attr(:selected, :string, default: nil)
  attr(:expanded, :any, default: nil)
  attr(:on_expand, :string, default: nil)
  attr(:on_select, :string, default: nil)
  attr(:target, :any, default: nil)

  def tree_view(assigns) do
    ~H"""
    <div class="petal-scope"><PetalComponents.Tree.tree id={@id} label={@label} items={@items} selected={@selected} expanded={@expanded} on_expand={@on_expand} select_event={@on_select} target={@target} show_guides/></div>
    """
  end

  attr(:role, :string, default: "assistant", values: ~w(user assistant system))
  slot(:avatar)
  slot(:actions)
  slot(:inner_block, required: true)

  def message(assigns) do
    ~H"""
    <PetalComponents.Chat.chat_message role={@role} class="petal-scope"><:avatar :if={@avatar != []}>{render_slot(@avatar)}</:avatar><:actions :if={@actions != []}>{render_slot(@actions)}</:actions>{render_slot(@inner_block)}</PetalComponents.Chat.chat_message>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, default: "message")
  attr(:label, :string, default: "Message")
  attr(:value, :string, default: "")
  attr(:placeholder, :string, default: "Add context…")
  attr(:disabled, :boolean, default: false)
  attr(:rest, :global, include: ~w(maxlength minlength required rows form))
  slot(:actions)

  @doc "Composer fields, not a nested form. Caller wraps in a form and owns submission/drafts; Enter inserts a newline."
  def composer(assigns) do
    ~H"""
    <div class="foundation-composer"><LiveforgeUI.InputComponents.textarea_field id={@id} name={@name} label={@label} value={@value} placeholder={@placeholder} disabled={@disabled} {@rest}/><div class="foundation-composer__actions">{render_slot(@actions)}</div></div>
    """
  end
end
