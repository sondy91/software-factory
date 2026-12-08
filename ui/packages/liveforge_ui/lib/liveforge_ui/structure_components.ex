defmodule LiveforgeUI.StructureComponents do
  @moduledoc "Generic application structure with native semantics and caller-owned content."
  use Phoenix.Component
  alias LiveforgeUI.{InputComponents, InteractiveComponents}

  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:tone, :string, default: "neutral", values: ~w(neutral info success warning danger))
  attr(:announcement, :string, default: "quiet", values: ~w(quiet polite assertive))
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:icon)
  slot(:inner_block)
  slot(:actions)

  def alert(assigns) do
    ~H"""
    <div {@rest} id={@id} class={["foundation-alert", "foundation-alert--#{@tone}", @class]}
      role={case @announcement do "polite" -> "status"; "assertive" -> "alert"; _ -> "note" end}
      aria-labelledby={@id <> "-title"} aria-describedby={if @inner_block != [], do: @id <> "-body"}>
      <div :if={@icon != []} class="foundation-alert__icon" aria-hidden="true">{render_slot(@icon)}</div>
      <div class="foundation-alert__content"><p id={@id <> "-title"} class="foundation-alert__title">{@title}</p>
        <div :if={@inner_block != []} id={@id <> "-body"} class="foundation-alert__body">{render_slot(@inner_block)}</div>
        <div :if={@actions != []} class="foundation-alert__actions">{render_slot(@actions)}</div>
      </div>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, default: "Breadcrumb")

  attr(:items, :list,
    default: [],
    doc: "Ordered {label, href_or_nil} pairs. Last item is the current page."
  )

  attr(:class, :any, default: nil)
  attr(:rest, :global)

  def breadcrumb(assigns) do
    ~H"""
    <nav {@rest} id={@id} class={["foundation-breadcrumb", @class]} aria-label={@label}>
      <ol><li :for={{{label, href}, index} <- Enum.with_index(@items)}>
        <span :if={index > 0} class="foundation-breadcrumb__separator" aria-hidden="true">/</span>
        <span :if={index == length(@items) - 1} aria-current="page">{label}</span>
        <.link :if={index < length(@items) - 1 && href} href={href}>{label}</.link>
        <span :if={index < length(@items) - 1 && !href}>{label}</span>
      </li></ol>
    </nav>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:options, :list, required: true)
  attr(:value, :any, default: nil)
  attr(:multiple, :boolean, default: false)
  attr(:disabled, :boolean, default: false)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  @doc "Segmented choices using native radios (single) or checkboxes (multiple). Use inside a caller-owned form."
  def toggle_group(assigns) do
    attrs =
      LiveforgeUI.FieldAttributes.describe(assigns.id, assigns.help, assigns.error, assigns.rest)

    assigns =
      assign(assigns,
        selected: Enum.map(List.wrap(assigns.value), &to_string/1),
        described: attrs.described,
        aria_invalid: attrs.aria_invalid,
        group_rest: attrs.rest
      )

    ~H"""
    <InputComponents.radio_group :if={!@multiple} id={@id} name={@name} label={@label} value={@value} options={@options}
      disabled={@disabled} help={@help} error={@error} class={["foundation-toggle", @class]} {@rest}/>
    <fieldset :if={@multiple} {@group_rest} id={@id} class={["foundation-toggle", "foundation-toggle--multiple", @class]}
      disabled={@disabled} aria-describedby={@described} aria-invalid={@aria_invalid}>
      <legend class="input-field__label">{@label}</legend>
      <input type="hidden" name={@name <> "[]"} value="" disabled={@disabled}/>
      <label :for={{{label, value}, index} <- Enum.with_index(@options)} class="input-field__choice" for={"#{@id}-#{index}"}>
        <input type="checkbox" id={"#{@id}-#{index}"} name={@name <> "[]"} value={value} checked={to_string(value) in @selected}/><span>{label}</span>
      </label>
      <p :if={@help} id={@id <> "-help"} class="input-field__help">{@help}</p>
      <p :if={@error} id={@id <> "-error"} class="input-field__error">{@error}</p>
    </fieldset>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def field_group(assigns) do
    assigns =
      assign(
        assigns,
        LiveforgeUI.FieldAttributes.describe(
          assigns.id,
          assigns.help,
          assigns.error,
          assigns.rest
        )
      )

    ~H"""
    <fieldset {@rest} id={@id} class={["foundation-field-group", @class]} disabled={@disabled} aria-describedby={@described} aria-invalid={@aria_invalid}>
      <legend>{@label}</legend>
      <p :if={@help} id={@id <> "-help"} class="input-field__help">{@help}</p>
      <div class="foundation-field-group__content">{render_slot(@inner_block)}</div>
      <p :if={@error} id={@id <> "-error"} class="input-field__error">{@error}</p>
    </fieldset>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:orientation, :string, default: "vertical", values: ~w(vertical horizontal both))
  attr(:size, :string, default: "md", values: ~w(auto sm md lg))
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def scroll_area(assigns) do
    ~H"""
    <div {@rest} id={@id} class={["foundation-scroll", "foundation-scroll--#{@orientation}", "foundation-scroll--#{@size}", @class]} role="region" aria-label={@label} tabindex="0">{render_slot(@inner_block)}</div>
    """
  end

  attr(:id, :string, required: true)
  attr(:caption, :string, required: true)
  attr(:caption_hidden, :boolean, default: false)
  attr(:rows, :list, default: [])
  attr(:empty_message, :string, default: "No records to display.")
  attr(:row_attrs, :any, default: nil, doc: "Optional row -> global attribute map callback")
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  slot :col, required: true do
    attr(:label, :string, required: true)
    attr(:row_header, :boolean)
    attr(:align, :string, values: ~w(left right))
  end

  @doc "A semantic table; sorting, selection and pagination remain separate caller-owned behavior."
  def table(assigns) do
    ~H"""
    <.scroll_area id={@id <> "-scroll"} label={@caption} orientation="horizontal" size="auto">
      <table {@rest} id={@id} class={["foundation-table", @class]}>
        <caption class={@caption_hidden && "sr-only"}>{@caption}</caption>
        <thead><tr><th :for={col <- @col} scope="col" class={"foundation-table__#{Map.get(col, :align, "left")}"}>{col.label}</th></tr></thead>
        <tbody>
          <tr :for={row <- @rows} {if @row_attrs, do: @row_attrs.(row), else: %{}}><%= for col <- @col do %><th :if={Map.get(col, :row_header, false)} scope="row" class={"foundation-table__#{Map.get(col, :align, "left")}"}>{render_slot(col, row)}</th><td :if={!Map.get(col, :row_header, false)} class={"foundation-table__#{Map.get(col, :align, "left")}"}>{render_slot(col, row)}</td><% end %></tr>
          <tr :if={@rows == []}><td colspan={max(length(@col), 1)} class="foundation-table__empty">{@empty_message}</td></tr>
        </tbody>
      </table>
    </.scroll_area>
    """
  end

  attr(:id, :string, required: true)
  attr(:side, :string, default: "right", values: ~w(left right bottom))
  attr(:disabled, :boolean, default: false)
  attr(:class, :any, default: nil)
  slot(:trigger, required: true)
  slot(:title, required: true)
  slot(:inner_block, required: true)
  slot(:footer)

  @doc "Edge-positioned modal using the same native dialog and Petal focus lifecycle as dialog/1."
  def sheet(assigns) do
    ~H"""
    <InteractiveComponents.dialog id={@id} disabled={@disabled} class={["foundation-sheet", "foundation-sheet--#{@side}", @class]}>
      <:trigger>{render_slot(@trigger)}</:trigger>
      <:title>{render_slot(@title)}</:title>
      {render_slot(@inner_block)}
      <:footer :if={@footer != []}>{render_slot(@footer)}</:footer>
    </InteractiveComponents.dialog>
    """
  end
end
