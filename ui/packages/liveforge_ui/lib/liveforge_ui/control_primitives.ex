defmodule LiveforgeUI.ControlPrimitives do
  @moduledoc "Composed controls backed by shared input/button APIs and public MIT Petal behavior."
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias LiveforgeUI.{FieldAttributes, InputComponents}
  alias PetalComponents.AlertDialog
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]

  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:description, :string, required: true)
  attr(:variant, :string, default: "default", values: ~w(default destructive))
  attr(:confirm_label, :string, default: "Continue")
  attr(:cancel_label, :string, default: "Cancel")
  attr(:on_confirm, JS, default: %JS{})
  attr(:on_cancel, JS, default: %JS{})

  attr(:trigger_disabled, :boolean,
    default: false,
    doc: "Disables only the optional opener. Caller owns decision authorization."
  )

  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:trigger)
  slot(:inner_block)

  def alert_dialog(assigns) do
    ~H"""
    <div class="petal-scope foundation-alert-dialog-scope">
      <.shared_button :if={@trigger != []} variant="outline" disabled={@trigger_disabled} aria-haspopup="dialog" aria-controls={@id} phx-click={AlertDialog.open_alert_dialog(@id)}>{render_slot(@trigger)}</.shared_button>
      <AlertDialog.alert_dialog id={@id} title={@title} description={@description} variant={@variant}
        confirm_label={@confirm_label} cancel_label={@cancel_label} on_confirm={@on_confirm} on_cancel={@on_cancel}
        class={["foundation-alert-dialog", @class]} {@rest}>{render_slot(@inner_block)}</AlertDialog.alert_dialog>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:orientation, :string, default: "horizontal", values: ~w(horizontal vertical))
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  @doc "A labelled action group with normal Tab order, not a roving-focus toolbar."
  def button_group(assigns) do
    ~H"""
    <div {@rest} id={@id} role="group" aria-label={@label} class={["foundation-button-group", "foundation-button-group--#{@orientation}", @class]}>{render_slot(@inner_block)}</div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:type, :string, default: "text", values: ~w(text email password search url tel number))
  attr(:value, :any, default: "")
  attr(:prefix, :string, default: nil)
  attr(:suffix, :string, default: nil)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:readonly, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:autocomplete, :string, default: nil)
  attr(:class, :any, default: nil)

  attr(:rest, :global,
    include: ~w(form autofocus inputmode max maxlength min minlength pattern placeholder step)
  )

  slot(:actions)

  def input_group(assigns) do
    external = assigns.rest[:"aria-describedby"] || assigns.rest["aria-describedby"]

    ids =
      [external, (assigns.prefix || assigns.suffix) && assigns.id <> "-affixes"]
      |> Enum.filter(& &1)
      |> Enum.join(" ")

    rest =
      Map.drop(assigns.rest, [:"aria-describedby", "aria-describedby"])
      |> Map.put(:"aria-describedby", if(ids == "", do: nil, else: ids))

    assigns = assign(assigns, :rest, rest)

    ~H"""
    <fieldset id={@id <> "-group"} class={["foundation-input-group", @class]} disabled={@disabled} aria-label={@label <> " controls"}>
      <InputComponents.input_field id={@id} name={@name} label={@label} type={@type} value={@value}
        help={@help} error={@error} disabled={@disabled} readonly={@readonly} required={@required} autocomplete={@autocomplete} {@rest}>
        <:leading :if={@prefix}><span aria-hidden="true">{@prefix}</span></:leading>
        <:trailing :if={@suffix || @actions != []}><span :if={@suffix} aria-hidden="true">{@suffix}</span>{render_slot(@actions)}</:trailing>
      </InputComponents.input_field>
      <span :if={@prefix || @suffix} id={@id <> "-affixes"} class="sr-only">{Enum.join(Enum.filter([@prefix, @suffix], & &1), " ")}</span>
    </fieldset>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:value, :integer, default: 50)
  attr(:min, :integer, default: 0)
  attr(:max, :integer, default: 100)
  attr(:step, :integer, default: 1)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global, include: ~w(form))

  @doc "Native single-thumb integer range. Value normalizes onto the step grid anchored at min."
  def slider(assigns) do
    unless assigns.max > assigns.min and assigns.step > 0,
      do: raise(ArgumentError, "slider requires max > min and step > 0")

    last_index = div(assigns.max - assigns.min, assigns.step)
    index = round((assigns.value - assigns.min) / assigns.step) |> max(0) |> min(last_index)
    value = assigns.min + index * assigns.step
    attrs = FieldAttributes.describe(assigns.id, assigns.help, assigns.error, assigns.rest)

    assigns =
      assign(assigns, attrs)
      |> assign(
        value: value,
        fill: round(100 * (value - assigns.min) / (assigns.max - assigns.min))
      )

    ~H"""
    <div id={@id <> "-slider"} phx-hook="RangeInput" class={["foundation-slider", @class]}>
      <div class="foundation-slider__heading"><label for={@id}>{@label}</label><span aria-hidden="true" data-range-value>{@value}</span></div>
      <input {@rest} type="range" id={@id} name={@name} min={@min} max={@max} step={@step} value={@value}
        style={"--range-fill: #{@fill}%"} disabled={@disabled} aria-describedby={@described} aria-invalid={@aria_invalid}/>
      <p :if={@help} id={@id <> "-help"} class="input-field__help">{@help}</p>
      <p :if={@error} id={@id <> "-error"} class="input-field__error">{@error}</p>
    </div>
    """
  end
end
