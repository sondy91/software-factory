defmodule LiveforgeUI.ThemeComponents do
  @moduledoc "Accessible controls for selecting a workspace accent."
  use Phoenix.Component
  alias LiveforgeUI.Theme

  attr(:id, :string, required: true)
  attr(:label, :string, default: "Accent theme")
  attr(:show_label, :boolean, default: false)

  def theme_picker(assigns) do
    assigns = assign(assigns, :options, Theme.options())

    ~H"""
    <div id={"#{@id}-picker"} phx-hook="ThemePicker">
      <label for={@id} class={if @show_label, do: nil, else: "sr-only"}><%= @label %></label>
      <select id={@id} data-accent-select>
        <option :for={{label, key} <- @options} value={key}><%= label %></option>
      </select>
    </div>
    """
  end
end
