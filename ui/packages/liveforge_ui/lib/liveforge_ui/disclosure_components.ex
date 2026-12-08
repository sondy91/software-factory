defmodule LiveforgeUI.DisclosureComponents do
  @moduledoc "Native disclosure rows with generic caller-provided content."
  use Phoenix.Component

  attr(:id, :string, required: true)
  attr(:multiple, :boolean, default: false)
  attr(:class, :any, default: nil)
  attr(:rest, :global)

  slot :item do
    attr(:title, :string, required: true)
    attr(:open, :boolean)
  end

  def accordion(assigns) do
    assigns =
      assign(assigns, :first_open, Enum.find_index(assigns.item, &Map.get(&1, :open, false)))

    ~H"""
    <div id={@id} class={["foundation-accordion", @class]} {@rest}>
      <p :if={@item == []} class="muted small">No sections available.</p>
      <details :for={{item, index} <- Enum.with_index(@item)}
        id={"#{@id}-#{index}"} name={unless @multiple, do: @id <> "-group"}
        open={Map.get(item, :open, false) and (@multiple or index == @first_open)}>
        <summary id={"#{@id}-heading-#{index}"}>{item.title}<span aria-hidden="true">⌄</span></summary>
        <div class="foundation-accordion__content">{render_slot(item)}</div>
      </details>
    </div>
    """
  end
end
