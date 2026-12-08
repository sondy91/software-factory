defmodule LiveforgeWeb.EvidenceComponents do
  @moduledoc "Accessible displays for caller-supplied source evidence."
  use Phoenix.Component
  alias Liveforge.Evidence

  attr(:id, :string, required: true)
  attr(:data, :map, default: %{})

  def sources(assigns) do
    assigns = assign(assigns, :snapshot, Evidence.normalize(assigns.data))

    ~H"""
    <section id={@id} class="evidence-panel" aria-label="Sources">
      <details class="evidence-disclosure">
        <summary><strong>Sources</strong><span>{length(@snapshot.sources)}</span></summary>
        <p class="evidence-note">Source details are supplied by the caller.</p>
        <p :if={@snapshot.invalid} class="evidence-note">Some sources were invalid, duplicated, or exceeded the display limit.</p>
        <p :if={@snapshot.sources == []} class="evidence-note">No sources supplied.</p>
        <ul :if={@snapshot.sources != []} class="evidence-list">
          <li :for={source <- @snapshot.sources}>
            <details open={source.id == @snapshot.selected_id}>
              <summary><span>{source.title}</span><span class="evidence-kind">{kind(source.kind)}</span></summary>
              <.source_details source={source} />
            </details>
          </li>
        </ul>
      </details>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:data, :map, default: %{})

  def inline_citation(assigns) do
    snapshot = Evidence.normalize(assigns.data)
    source = Enum.find(snapshot.sources, &(&1.id == snapshot.selected_id))
    assigns = assign(assigns, :source, source)

    ~H"""
    <details :if={@source} id={@id} class="evidence-inline">
        <summary aria-label={"Citation: #{@source.title}"}>{@source.title}</summary>
        <div class="evidence-popover"><strong>{@source.title}</strong><span class="evidence-kind">{kind(@source.kind)}</span><.source_details source={@source} /></div>
    </details>
    <span :if={!@source} id={@id} class="evidence-missing">Source unavailable</span>
    """
  end

  attr(:source, :map, required: true)

  defp source_details(assigns) do
    ~H"""
    <div class="evidence-detail">
      <p :if={@source.excerpt != ""}>{@source.excerpt}</p>
      <p :if={@source.path != ""}><span>Path: </span><code>{@source.path}</code></p>
      <p :if={@source.provenance != ""}><span>Provenance: </span>{@source.provenance}</p>
      <p :if={@source.url.value != ""}><a :if={@source.url.allowed} href={@source.url.value}>{@source.url.value}</a><span :if={!@source.url.allowed}>{@source.url.value}</span></p>
    </div>
    """
  end

  defp kind(:repository), do: "Repository"
  defp kind(:documentation), do: "Documentation"
  defp kind(:test_log), do: "Test log"
  defp kind(:reference), do: "Reference"
  defp kind(_), do: "Other"
end
