defmodule LiveforgeUI.DisplayComponents do
  @moduledoc "Generic display primitives. Values and loading state remain caller-owned."
  use Phoenix.Component
  alias PetalComponents.{Badge, Skeleton, Pagination}

  attr(:tone, :string, default: "neutral", values: ~w(neutral success warning danger info))
  attr(:variant, :string, default: "outline", values: ~w(outline solid soft))
  attr(:size, :string, default: "md", values: ~w(sm md))
  attr(:dot, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:inner_block, required: true)

  def badge(assigns) do
    ~H"""
    <Badge.badge color="gray" variant="outline" size={@size} dot={@dot}
      class={["foundation-badge", "foundation-badge--#{@tone}", "foundation-badge--#{@variant}", @class]} {@rest}>
      {render_slot(@inner_block)}
    </Badge.badge>
    """
  end

  attr(:id, :string, required: true)
  attr(:name, :string, required: true)
  attr(:src, :string, default: nil)
  attr(:size, :string, default: "md", values: ~w(sm md lg))
  attr(:decorative, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  def avatar(assigns) do
    initials =
      assigns.name
      |> String.split()
      |> Enum.take(2)
      |> Enum.map_join(&String.first/1)
      |> String.upcase()

    assigns =
      assign(assigns,
        initials: if(initials == "", do: "?", else: initials),
        display_name:
          if(String.trim(assigns.name) == "", do: "Unknown identity", else: assigns.name)
      )

    ~H"""
    <span {@rest} id={@id} class={["foundation-avatar", "foundation-avatar--#{@size}", @class]}
      role={unless @decorative, do: "img"} aria-label={unless @decorative, do: @display_name} aria-hidden={@decorative && "true"}>
      <span aria-hidden="true">{@initials}</span>
      <img :if={@src} id={@id <> "-image"} src={@src} alt="" decoding="async" phx-hook="AvatarImage" />
    </span>
    """
  end

  attr(:orientation, :string, default: "horizontal", values: ~w(horizontal vertical))
  attr(:decorative, :boolean, default: true)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  def separator(assigns) do
    ~H"""
    <div {@rest} class={["foundation-separator", "foundation-separator--#{@orientation}", @class]}
      role={if @decorative, do: "presentation", else: "separator"}
      aria-hidden={@decorative && "true"} aria-orientation={unless @decorative, do: @orientation}></div>
    """
  end

  attr(:label, :string, required: true)
  attr(:value, :any, default: nil)
  attr(:max, :integer, default: 100)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  def progress(assigns) do
    unless assigns.max > 0 and (is_nil(assigns.value) or is_number(assigns.value)),
      do: raise(ArgumentError, "progress requires max > 0 and a numeric or nil value")

    assigns =
      assign(
        assigns,
        :bounded,
        if(is_nil(assigns.value), do: nil, else: assigns.value |> max(0) |> min(assigns.max))
      )

    ~H"""
    <progress {@rest} class={["foundation-progress", @class]} max={@max} value={@bounded} aria-label={@label}>{if @bounded, do: "#{@bounded} / #{@max}", else: "In progress"}</progress>
    """
  end

  attr(:shape, :string, default: "text", values: ~w(text block circle))
  attr(:animation, :string, default: "pulse", values: ~w(pulse none))
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  @doc "Decorative placeholder. Put a group-level loading label and aria-busy on the caller's container."
  def skeleton(assigns) do
    ~H"""
    <Skeleton.skeleton variant={@shape} animation={@animation}
      class={["foundation-skeleton", "foundation-skeleton--#{@shape}", @class]} {@rest} />
    """
  end

  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:description, :string, default: nil)
  attr(:class, :any, default: nil)
  attr(:rest, :global)
  slot(:icon)
  slot(:inner_block)
  slot(:actions)

  def empty_state(assigns) do
    ~H"""
    <section {@rest} id={@id} class={["foundation-empty", @class]} aria-labelledby={@id <> "-title"} aria-describedby={@description && @id <> "-description"}>
      <div :if={@icon != []} class="foundation-empty__icon" aria-hidden="true">{render_slot(@icon)}</div>
      <h3 id={@id <> "-title"}>{@title}</h3>
      <p :if={@description} id={@id <> "-description"}>{@description}</p>
      {render_slot(@inner_block)}
      <div :if={@actions != []} class="foundation-empty__actions">{render_slot(@actions)}</div>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, default: "Pagination")
  attr(:page, :integer, default: 1)
  attr(:total_pages, :integer, default: 1)
  attr(:path, :string, default: "/:page")
  attr(:on_change, :string, default: nil)
  attr(:target, :any, default: nil)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  @doc "Windowed Petal pagination: href navigation by default, or a caller event carrying the string page parameter."
  def pagination(assigns) do
    total = max(assigns.total_pages, 1)
    assigns = assign(assigns, total: total, bounded_page: assigns.page |> max(1) |> min(total))

    ~H"""
    <Pagination.pagination {@rest} id={@id} aria_label={@label} current_page={@bounded_page}
      total_pages={@total} path={@path} event={@on_change || false} target={@target}
      show_boundary_chevrons={true} class={["foundation-pagination", @class]} />
    """
  end
end
