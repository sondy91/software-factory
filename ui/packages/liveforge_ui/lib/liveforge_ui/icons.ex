defmodule LiveforgeUI.Icons do
  @moduledoc "Server-rendered icons from retained Lucide and Heroicons subsets. Use names/0; unsupported names fail explicitly. Labels are optional for meaningful standalone icons; name icon-only actions on their button."
  use Phoenix.Component

  @names [
    "arrow-up",
    "chevron-down",
    "hero-arrow-path-mini",
    "hero-arrow-up-tray",
    "hero-arrow-up",
    "hero-check-circle-solid",
    "hero-check-mini",
    "hero-chevron-down-mini",
    "hero-chevron-left-solid",
    "hero-chevron-right-mini",
    "hero-chevron-right-solid",
    "hero-clipboard",
    "hero-document",
    "hero-exclamation-circle-solid",
    "hero-exclamation-triangle-solid",
    "hero-eye-slash",
    "hero-eye",
    "hero-folder-open",
    "hero-folder",
    "hero-information-circle-solid",
    "hero-magnifying-glass-mini",
    "hero-magnifying-glass",
    "hero-plus-mini",
    "hero-x-mark-mini",
    "hero-x-mark"
  ]
  def names, do: @names
  attr(:name, :string, required: true, values: @names)
  attr(:label, :string, default: nil)
  attr(:class, :string, default: "")

  def icon(assigns) do
    unless assigns.name in @names, do: raise(ArgumentError, "unsupported icon name")

    ~H"""
    <svg :if={!String.starts_with?(@name, "hero-")} class={["icon", @class]} xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden={if is_nil(@label), do: "true"} aria-label={@label} role={if @label, do: "img"} focusable="false" data-icon={@name}>
      <path :if={@name == "arrow-up"} d="m5 12 7-7 7 7" />
      <path :if={@name == "arrow-up"} d="M12 19V5" />
      <path :if={@name == "chevron-down"} d="m6 9 6 6 6-6" />
    </svg>
    <span :if={String.starts_with?(@name, "hero-")} class="petal-scope" role={if @label, do: "img"} aria-label={@label} aria-hidden={if is_nil(@label), do: "true"}><PetalComponents.Icon.icon name={@name} class={@class} aria-hidden="true"/></span>
    """
  end
end
