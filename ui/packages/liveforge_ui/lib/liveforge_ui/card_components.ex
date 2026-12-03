defmodule LiveforgeUI.CardComponents do
  @moduledoc "A composable, token-styled card for application content."
  use Phoenix.Component

  attr(:id, :string, default: nil)
  attr(:class, :any, default: nil)
  attr(:title, :string, default: nil)
  attr(:description, :string, default: nil)
  attr(:heading_level, :integer, default: 2, values: [2, 3, 4, 5, 6])
  attr(:padding, :string, default: "md", values: ~w(none sm md lg))
  attr(:rest, :global)
  slot(:header)
  slot(:inner_block)
  slot(:footer)

  @doc """
  Renders a card with optional title, description, header, content and footer.
  Select a heading level appropriate to the surrounding page. An ID and title
  associate the card with its heading; caller-provided content remains flexible.
  """
  def card(assigns) do
    ~H"""
    <div id={@id} class={["card", "foundation-card", "foundation-card--#{@padding}", @class]} role={if @id && @title, do: "group"} aria-labelledby={if @id && @title, do: @id <> "-title"} {@rest}>
      <header :if={@title || @description || @header != []} class="foundation-card__header">
        <.dynamic_tag :if={@title} tag_name={"h#{@heading_level}"} id={if @id, do: @id <> "-title"} class="foundation-card__title">{@title}</.dynamic_tag>
        <p :if={@description} class="foundation-card__description">{@description}</p>
        {render_slot(@header)}
      </header>
      <div :if={@inner_block != []} class="foundation-card__content">{render_slot(@inner_block)}</div>
      <footer :if={@footer != []} class="foundation-card__footer">{render_slot(@footer)}</footer>
    </div>
    """
  end
end
