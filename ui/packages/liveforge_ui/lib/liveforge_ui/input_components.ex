defmodule LiveforgeUI.InputComponents do
  @moduledoc "Accessible, controlled native form controls."
  use Phoenix.Component

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)

  attr(:type, :string,
    default: "text",
    values: ~w(text email password search url tel number date time datetime-local month week)
  )

  attr(:value, :any, default: "")
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:readonly, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:autocomplete, :string, default: nil)
  attr(:class, :any, default: nil)

  attr(:rest, :global,
    include: ~w(autofocus form inputmode max maxlength min minlength pattern placeholder step)
  )

  slot(:leading)
  slot(:trailing)

  def input_field(assigns) do
    assigns = described(assigns)

    ~H"""
    <div class={["input-field", @error && "input-field--invalid", @class]}>
      <label class={["input-field__label", @label_hidden && "input-field__label--hidden"]} for={@id}>{@label}</label>
      <div class={["input-field__frame", (@leading != [] or @trailing != []) && "input-field__frame--adorned"]}>
        <span :if={@leading != []} class="input-field__leading">{render_slot(@leading)}</span>
      <input id={@id} name={@name} type={@type} value={@value} class="input-field__control pc-text-input" disabled={@disabled} readonly={@readonly} required={@required} autocomplete={@autocomplete} {@rest} aria-describedby={@described} aria-invalid={@aria_invalid} />
        <span :if={@trailing != []} class="input-field__trailing">{render_slot(@trailing)}</span>
      </div>
      <.messages id={@id} help={@help} error={@error} />
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)
  attr(:value, :any, default: "")
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:class, :any, default: nil)

  attr(:rest, :global,
    include:
      ~w(autocomplete autofocus cols form maxlength minlength placeholder readonly rows wrap)
  )

  def textarea_field(assigns) do
    assigns = described(assigns)

    ~H"""
    <div class={["input-field", @error && "input-field--invalid", @class]}>
      <label class={["input-field__label", @label_hidden && "input-field__label--hidden"]} for={@id}>{@label}</label>
      <textarea id={@id} name={@name} class="input-field__control" disabled={@disabled} required={@required} {@rest} aria-describedby={@described} aria-invalid={@aria_invalid}>{"\n"}{@value}</textarea>
      <.messages id={@id} help={@help} error={@error} />
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)
  attr(:value, :any, default: nil)
  attr(:options, :list, required: true)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global, include: ~w(autocomplete autofocus form size))

  def select_field(assigns) do
    assigns = described(assigns)

    ~H"""
    <div class={["input-field", @error && "input-field--invalid", @class]}>
      <label class={["input-field__label", @label_hidden && "input-field__label--hidden"]} for={@id}>{@label}</label>
      <select id={@id} name={@name} class="input-field__control" disabled={@disabled} required={@required} {@rest} aria-describedby={@described} aria-invalid={@aria_invalid}>
        <option :for={{label, value} <- @options} value={value} selected={selected?(value, @value)}>{label}</option>
      </select>
      <.messages id={@id} help={@help} error={@error} />
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)
  attr(:value, :any, default: "true")
  attr(:checked, :boolean, default: false)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:indeterminate, :boolean, default: false)
  attr(:rest, :global, include: ~w(autofocus form))
  def checkbox_field(assigns), do: boolean_field(assign(assigns, :switch, false))

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)
  attr(:value, :any, default: "true")
  attr(:checked, :boolean, default: false)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global, include: ~w(autofocus form))

  def switch_field(assigns),
    do: boolean_field(assign(assigns, switch: true, indeterminate: false))

  defp boolean_field(assigns) do
    assigns = described(assigns)

    ~H"""
    <div id={@id <> "-boolean"} phx-hook={unless @switch, do: "MixedCheckbox"} data-mixed={to_string(@indeterminate)} class={["input-field", "input-field--boolean", @error && "input-field--invalid", @class]}>
      <input type="hidden" name={@name} value="false" disabled={@disabled} form={@rest[:form]} />
      <label class="input-field__choice" for={@id}>
        <input id={@id} type="checkbox" name={@name} value={@value} checked={@checked} disabled={@disabled} required={@required} role={if @switch, do: "switch"} class={if @switch, do: "input-field__switch", else: "input-field__checkbox"} {@rest} aria-describedby={@described} aria-invalid={@aria_invalid} />
        <span class={@label_hidden && "input-field__label--hidden"}>{@label}</span>
      </label>
      <.messages id={@id} help={@help} error={@error} />
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)
  attr(:value, :any, default: nil)
  attr(:options, :list, required: true)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global, include: ~w(form))

  def radio_group(assigns) do
    assigns = described(assigns)

    ~H"""
    <fieldset id={@id} class={["input-field", "input-field--group", @error && "input-field--invalid", @class]} disabled={@disabled} aria-describedby={@described} aria-invalid={@aria_invalid}>
      <legend class={["input-field__label", @label_hidden && "input-field__label--hidden"]}>{@label}</legend>
      <label :for={{{label, value}, index} <- Enum.with_index(@options)} class="input-field__choice" for={"#{@id}-#{index}"}>
        <input id={"#{@id}-#{index}"} type="radio" name={@name} value={value} checked={selected?(value, @value)} required={@required} {@rest} />
        <span>{label}</span>
      </label>
      <.messages id={@id} help={@help} error={@error} />
    </fieldset>
    """
  end

  attr(:id, :string, required: true)
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)

  defp messages(assigns) do
    ~H"""
    <p :if={@help} id={@id <> "-help"} class="input-field__help">{@help}</p>
    <p :if={@error} id={@id <> "-error"} class="input-field__error">{@error}</p>
    """
  end

  defp described(assigns),
    do:
      assign(
        assigns,
        LiveforgeUI.FieldAttributes.describe(
          assigns.id,
          assigns.help,
          assigns.error,
          assigns.rest
        )
      )

  defp selected?(_, nil), do: false
  defp selected?(option, value), do: to_string(option) == to_string(value)
end
