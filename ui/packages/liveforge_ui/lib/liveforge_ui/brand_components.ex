defmodule LiveforgeUI.BrandComponents do
  @moduledoc "Configurable brand elements and accessible wrappers around Petal primitives."
  use Phoenix.Component
  alias PetalComponents.{Button, Loading}

  attr(:id, :string, required: true)
  attr(:variant, :string, default: "lockup", values: ~w(mark lockup))
  attr(:mark, :string, default: "monogram", values: ~w(monogram sigil))
  attr(:size, :string, default: "md", values: ~w(sm md lg))
  attr(:decorative, :boolean, default: false)

  attr(:name, :string, default: "Workspace")

  def brand_logo(assigns) do
    ~H"""
    <span id={@id} class={["brand-logo", "brand-logo--#{@size}", "brand-logo--#{@variant}"]} aria-hidden={if @decorative, do: "true"}>
      <svg class="brand-logo__mark" viewBox="0 0 48 48" fill="currentColor" aria-hidden="true" focusable="false">
        <path :if={@mark == "monogram"} d="M10 3h12l14 7 5 10-4 5-6-4-3-5-8-4v24l8-4 3-5 6-4 4 5-5 10-14 7H10z" />
        <path :if={@mark == "monogram"} d="M23 3l12 5 6 8-5 4-5-7-8-4zm0 42l12-5 6-8-5-4-5 7-8 4z" />
        <path :if={@mark == "sigil"} d="M24 2l5 16 14-8-8 16 8 13-15-5-4 12-4-12-15 5 8-13-8-16 14 8z" />
      </svg>
      <span :if={@variant == "lockup"} class="brand-logo__wordmark">{@name}</span>
      <span :if={@variant == "mark" and not @decorative} class="brand-sr-only">{@name}</span>
    </span>
    """
  end

  attr(:id, :string, required: true)
  attr(:size, :string, default: "md", values: ~w(sm md lg))
  attr(:label, :string, default: "Loading…")
  attr(:variant, :string, default: "spinner", values: ~w(spinner brand))
  attr(:decorative, :boolean, default: false)

  def loading_indicator(assigns) do
    ~H"""
    <span id={@id} class={["petal-scope", "brand-loading", "brand-loading--#{@size}"]} role={if !@decorative, do: "status"} aria-hidden={if @decorative, do: "true"}>
      <.brand_logo :if={@variant == "brand"} id={@id <> "-mark"} variant="mark" size={@size} decorative />
      <Loading.spinner size={@size} class="brand-loading__spinner" aria-hidden="true" />
      <span :if={!@decorative} class="brand-loading__label">{@label}</span>
    </span>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:name, :string, required: true)
  attr(:type, :string, default: "text", values: ~w(text email password))
  attr(:value, :string, default: "")
  attr(:error, :string, default: nil)
  attr(:help, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:readonly, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:autocomplete, :string, default: nil)
  attr(:rest, :global, include: ~w(inputmode maxlength minlength placeholder pattern))

  def form_field(assigns) do
    ~H"""
    <LiveforgeUI.InputComponents.input_field id={@id} name={@name} label={@label}
      type={@type} value={@value} help={@help} error={@error} disabled={@disabled}
      readonly={@readonly} required={@required} autocomplete={@autocomplete} {@rest} />
    """
  end

  attr(:variant, :string, default: "primary", values: ~w(primary outline ghost danger))
  attr(:size, :string, default: "md", values: ~w(sm md lg))
  attr(:loading, :boolean, default: false)
  attr(:disabled, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:icon_only, :boolean, default: false)
  attr(:label, :string, default: nil, doc: "Accessible name required for icon-only buttons")
  attr(:type, :string, default: "button")
  attr(:rest, :global, include: ~w(name value form))
  slot(:inner_block, required: true)

  def shared_button(assigns) do
    if assigns.icon_only and (not is_binary(assigns.label) or String.trim(assigns.label) == "") do
      raise ArgumentError, "icon-only buttons require a non-empty label"
    end

    assigns =
      assign(
        assigns,
        :petal_variant,
        if(assigns.variant in ["primary", "danger"], do: "solid", else: assigns.variant)
      )

    ~H"""
    <span class="petal-scope brand-button-scope"><Button.button variant={@petal_variant} color={if @variant == "danger", do: "danger", else: "primary"} size={if @icon_only, do: "icon", else: @size} loading={@loading} disabled={@disabled or @loading} type={@type} class={["brand-button", @class]} aria-label={if @icon_only, do: @label} aria-busy={if @loading, do: "true"} {@rest}>{render_slot(@inner_block)}</Button.button></span>
    """
  end

end
