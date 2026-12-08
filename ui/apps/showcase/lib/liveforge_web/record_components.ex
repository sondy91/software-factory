defmodule LiveforgeWeb.RecordComponents do
  @moduledoc "Reusable record browsing, identity, and activity components."
  use Phoenix.Component
  import LiveforgeUI.CardComponents, only: [card: 1]

  @doc "A results pane with an optional detail pane. On small screens a detail with a back path takes the full width."
  attr(:id, :string, required: true)
  attr(:back_path, :string, default: nil)
  attr(:back_label, :string, default: "Back to results")
  attr(:patch, :boolean, default: false)
  slot(:results, required: true)
  slot(:detail)

  def record_browser(assigns) do
    ~H"""
    <div id={@id} class={["record-browser", @detail != [] && "has-detail", @detail != [] && @back_path && "has-mobile-back"]}>
      <div class="record-browser__results">{render_slot(@results)}</div>
      <div :if={@detail != []} class="record-browser__detail">
        <.link :if={@back_path && @patch} class="record-browser__back" patch={@back_path}>← {@back_label}</.link>
        <.link :if={@back_path && !@patch} class="record-browser__back" href={@back_path}>← {@back_label}</.link>
        {render_slot(@detail)}
      </div>
    </div>
    """
  end

  @doc "A record heading with caller-provided identity, actions, and facts."
  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:description, :string, default: nil)
  slot(:identity)
  slot(:actions)
  slot(:facts)
  slot(:inner_block)

  def record_detail(assigns) do
    ~H"""
    <.card id={@id} class="record-detail" padding="none" role="group" aria-labelledby={@id <> "-title"}>
      <header class="record-detail__header">
        <div :if={@identity != []} class="record-detail__identity">{render_slot(@identity)}</div>
        <div class="record-detail__heading"><h2 id={@id <> "-title"}>{@title}</h2><p :if={@description}>{@description}</p></div>
        <div :if={@actions != []} class="record-detail__actions">{render_slot(@actions)}</div>
      </header>
      <div :if={@facts != []} class="record-detail__facts">{render_slot(@facts)}</div>
      <div :if={@inner_block != []} class="record-detail__body">{render_slot(@inner_block)}</div>
    </.card>
    """
  end

  @doc "A worker's image or initials alongside their name and optional role."
  attr(:name, :string, required: true)
  attr(:role, :string, default: nil)
  attr(:image_src, :string, default: nil)
  attr(:image_alt, :string, default: "")

  def worker_identity(assigns) do
    assigns = assign(assigns, :initials, initials(assigns.name))

    ~H"""
    <span class="worker-identity">
      <img :if={@image_src} class="worker-identity__avatar" src={@image_src} alt={@image_alt} />
      <span :if={!@image_src} class="worker-identity__avatar worker-identity__initials" aria-hidden="true">{@initials}</span>
      <span class="worker-identity__text"><strong>{@name}</strong><span :if={@role}>{@role}</span></span>
    </span>
    """
  end

  @doc "A compact list of recent events. Each event has a title and optional detail, timestamp, and href."
  attr(:id, :string, required: true)
  attr(:events, :list, default: [])
  attr(:empty_message, :string, default: "No recent activity.")

  def activity_feed(assigns) do
    ~H"""
    <div id={@id} class="activity-feed">
      <p :if={@events == []} class="activity-feed__empty">{@empty_message}</p>
      <ol :if={@events != []} class="activity-feed__list">
        <li :for={event <- @events} class="activity-feed__item">
          <span class="activity-feed__dot" aria-hidden="true"></span>
          <div class="activity-feed__content">
            <a :if={Map.get(event, :href)} href={event.href} class="activity-feed__title">{event.title}</a>
            <strong :if={!Map.get(event, :href)} class="activity-feed__title">{event.title}</strong>
            <p :if={Map.get(event, :detail)}>{event.detail}</p>
            <time :if={Map.get(event, :timestamp)} datetime={Map.get(event, :datetime)}>{event.timestamp}</time>
          </div>
        </li>
      </ol>
    </div>
    """
  end

  @doc "A labelled set of navigation links. Each option has label, href, and optional current? keys."
  attr(:label, :string, required: true)
  attr(:options, :list, required: true)
  attr(:patch, :boolean, default: false)

  def view_switch(assigns) do
    ~H"""
    <nav class="view-switch" aria-label={@label}>
      <%= for option <- @options do %>
        <.link :if={@patch} patch={option.href} aria-current={if Map.get(option, :current?, false), do: "page"}>{option.label}</.link>
        <.link :if={!@patch} href={option.href} aria-current={if Map.get(option, :current?, false), do: "page"}>{option.label}</.link>
      <% end %>
    </nav>
    """
  end

  defp initials(name) do
    name
    |> String.split(~r/\s+/, trim: true)
    |> Enum.take(2)
    |> Enum.map_join(&String.first/1)
    |> String.upcase()
  end
end
