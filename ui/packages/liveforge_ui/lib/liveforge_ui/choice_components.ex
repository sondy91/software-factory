defmodule LiveforgeUI.ChoiceComponents do
  @moduledoc "Shared searchable choice and tab controls."
  use Phoenix.Component
  alias PetalComponents.ComboBox

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:label, :string, required: true)
  attr(:label_hidden, :boolean, default: false)
  attr(:value, :any, default: nil)
  attr(:options, :list, required: true)
  attr(:multiple, :boolean, default: false)
  attr(:max_items, :integer, default: nil)
  attr(:remote_event, :string, default: nil)
  attr(:remote_target, :any, default: nil)
  attr(:search_timeout, :integer, default: 8000)
  attr(:loading_label, :string, default: "Searching…")
  attr(:help, :string, default: nil)
  attr(:error, :string, default: nil)
  attr(:disabled, :boolean, default: false)
  attr(:required, :boolean, default: false)
  attr(:placeholder, :string, default: "Select an option")
  attr(:no_results_text, :string, default: "No results found")
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  def combobox_field(assigns) do
    unless is_nil(assigns.max_items) or assigns.max_items > 0,
      do: raise(ArgumentError, "max_items must be positive or nil")

    unless assigns.search_timeout in 500..60000,
      do: raise(ArgumentError, "search_timeout must be between 500 and 60000 ms")

    invalid =
      if assigns.error,
        do: "true",
        else: assigns.rest[:"aria-invalid"] || assigns.rest["aria-invalid"]

    array_name =
      if String.ends_with?(assigns.name, "[]"), do: assigns.name, else: assigns.name <> "[]"

    described =
      [
        assigns.rest[:"aria-describedby"] || assigns.rest["aria-describedby"],
        assigns.help && "#{assigns.id}-help",
        assigns.error && "#{assigns.id}-validation-error"
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")

    rest =
      Map.drop(assigns.rest, [
        :"aria-describedby",
        "aria-describedby",
        :"aria-invalid",
        "aria-invalid"
      ])

    assigns =
      assign(assigns,
        described: if(described == "", do: nil, else: described),
        invalid: invalid,
        array_name: array_name,
        rest: rest
      )

    ~H"""
    <div class={["input-field", @error && "input-field--invalid", @class]}>
      <label class={["input-field__label", @label_hidden && "input-field__label--hidden"]} for={@id <> "-input"}>{@label}</label>
      <fieldset class="choice-control-group" disabled={@disabled}>
      <input :if={@multiple} type="hidden" name={@array_name} value="" disabled={@disabled}/>
      <ComboBox.combo_box id={@id} name={@name} label={@label} value={@value} options={@options} disabled={@disabled} required={@required} placeholder={@placeholder} no_results_text={@no_results_text} multiple={@multiple} max_items={@max_items} remote_options_event_name={@remote_event} remote_options_target={@remote_target} loading_label={@loading_label} data-search-timeout={@search_timeout} data-described-by={@described} data-invalid={@invalid} data-error-id={@error && @id <> "-validation-error"} {@rest}>
        <:footer :if={@remote_event}><p id={@id <> "-search-status"} phx-update="ignore" data-choice-search-status class="choice-search-status" role="status" hidden></p></:footer>
      </ComboBox.combo_box>
      </fieldset>
      <p :if={@help} id={@id <> "-help"} class="input-field__help">{@help}</p>
      <p :if={@error} id={@id <> "-validation-error"} class="input-field__error">{@error}</p>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:selected, :string, default: nil)
  attr(:on_change, :string, default: nil)
  attr(:class, :any, default: nil)

  slot :tab, required: true do
    attr(:id, :string, required: true)
    attr(:label, :string, required: true)
    attr(:disabled, :boolean)
  end

  def tabs(assigns) do
    enabled = Enum.reject(assigns.tab, &Map.get(&1, :disabled, false))
    selected = Enum.find(enabled, &(&1.id == assigns.selected)) || List.first(enabled)
    assigns = assign(assigns, :active_id, selected && selected.id)

    ~H"""
    <div id={@id} class={["choice-tabs", @class]} phx-hook="ChoiceTabs" data-selected={@active_id} data-on-change={@on_change}>
      <div class="choice-tabs__list" role="tablist" aria-label={@label}>
        <button :for={tab <- @tab} type="button" id={"#{@id}-tab-#{tab.id}"} role="tab" aria-controls={"#{@id}-panel-#{tab.id}"} aria-selected={to_string(tab.id == @active_id)} tabindex={if tab.id == @active_id, do: "0", else: "-1"} disabled={Map.get(tab, :disabled, false)} data-tab-value={tab.id} class="choice-tabs__tab">{tab.label}</button>
      </div>
      <div :for={tab <- @tab} id={"#{@id}-panel-#{tab.id}"} role="tabpanel" aria-labelledby={"#{@id}-tab-#{tab.id}"} tabindex="0" hidden={tab.id != @active_id} class="choice-tabs__panel">{render_slot(tab)}</div>
    </div>
    """
  end
end
