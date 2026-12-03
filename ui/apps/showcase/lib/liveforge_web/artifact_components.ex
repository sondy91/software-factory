defmodule LiveforgeWeb.ArtifactComponents do
  @moduledoc "An inventory and escaped text preview for generated artifacts."
  use Phoenix.Component
  alias Liveforge.Artifacts
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:artifacts, :list, default: [])
  attr(:selected_id, :string, default: nil)
  attr(:status, :atom, default: :ready)
  attr(:on_select, :string, default: "select_artifact")

  def artifact_browser(assigns) do
    items = Artifacts.normalize(assigns.artifacts)
    selected_id = Artifacts.select(items, nil, assigns.selected_id)

    assigns =
      assigns
      |> assign(:items, items)
      |> assign(:selected, Enum.find(items, &(&1.id == selected_id)))

    ~H"""
    <section id={@id} class="artifact-browser" aria-label="Generated artifacts">
      <header class="artifact-heading"><div><p class="artifact-kicker">SESSION OUTPUTS</p><h3>Generated artifacts</h3><p>Fictional sample outputs from this run.</p></div><span class="artifact-count">{length(@items)} artifacts</span></header>
      <p :if={@status == :failed} class="artifact-state" role="alert">Artifacts could not be loaded. Try again when the source is available.</p>
      <p :if={@status != :failed and @items == []} class="artifact-state">No artifacts yet. Generated outputs will appear here.</p>
      <div :if={@status != :failed and @items != []} class="artifact-layout">
        <div class="artifact-inventory"><div class="artifact-section-label">ARTIFACTS <span>{length(@items)}</span></div><ul>
          <li :for={item <- @items}><button type="button" class={["artifact-row", @selected && item.id == @selected.id && "is-selected"]} aria-pressed={to_string(@selected && item.id == @selected.id)} phx-click={JS.push(@on_select, value: %{id: item.id})}><span class={"artifact-icon kind-#{item.kind}"} aria-hidden="true">{icon(item.kind)}</span><span class="artifact-row-copy"><strong>{item.name}</strong><small>{Artifacts.kind_label(item.kind)} · {Artifacts.format_size(item.size)}</small></span><span class="artifact-chevron" aria-hidden="true">›</span></button></li>
        </ul></div>
        <article :if={@selected} class="artifact-detail" aria-live="polite"><div class="artifact-detail-heading"><div><p class="artifact-kicker">SELECTED ARTIFACT</p><h4>{@selected.name}</h4><p>{@selected.filename}</p></div><span class="artifact-type">{Artifacts.kind_label(@selected.kind)}</span></div>
          <dl class="artifact-meta"><div><dt>Source session</dt><dd><a :if={@selected.session_path} href={@selected.session_path}>{@selected.session} <span aria-hidden="true">↗</span></a><span :if={!@selected.session_path}>{@selected.session || "Unknown"}</span></dd></div><div><dt>Attempt</dt><dd>{if @selected.attempt, do: "##{@selected.attempt}", else: "Unknown"}</dd></div><div><dt>Size</dt><dd>{Artifacts.format_size(@selected.size)}</dd></div><div><dt>Content type</dt><dd>{@selected.content_type || "Unknown"}</dd></div></dl>
          <div class="artifact-preview"><div class="artifact-preview-heading"><strong>Preview</strong><span>Plain text</span></div><pre :if={@selected.preview}><code>{@selected.preview}</code></pre><p :if={!@selected.preview} class="artifact-preview-empty">No preview is available for this artifact.</p></div>
        </article>
      </div>
    </section>
    """
  end

  defp icon(:report), do: "≡"
  defp icon(:patch), do: "±"
  defp icon(:test_results), do: "✓"
  defp icon(_), do: "?"
end
