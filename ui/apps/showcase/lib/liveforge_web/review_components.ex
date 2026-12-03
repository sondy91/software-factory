defmodule LiveforgeWeb.ReviewComponents do
  @moduledoc "Native source-review and collapsible trace components. All external text is escaped."
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  import LiveforgeWeb.Components, only: [status: 1]

  @doc "Selectable source with line numbers, highlighted lines, local wrapping and clipboard feedback. Elixir uses existing Makeup tokens; other language labels render as plain text."
  attr(:id, :string, required: true)
  attr(:code, :string, required: true)
  attr(:language, :string, default: "text")
  attr(:filename, :string, default: nil)
  attr(:line_numbers, :boolean, default: true)
  attr(:highlight_lines, :list, default: [])
  attr(:wrap, :boolean, default: false)

  def code_block(assigns) do
    limited = String.slice(assigns.code, 0, 100_000)

    assigns =
      assigns
      |> assign(:tokens, Liveforge.Code.lines(limited, assigns.language))
      |> assign(:truncated, limited != assigns.code)
      |> assign(:display_code, limited)

    ~H"""
    <section id={@id} class={"card code-block #{if @wrap, do: "code-wrap", else: ""}"} phx-hook="CodeBlock" aria-label={@filename || "Code block"}>
      <div class="section-head"><div><h3>{@filename || "Code snippet"}</h3><span class="mono small muted">{@language}{if @language != "elixir", do: " · plain text", else: " · syntax highlighted"}</span></div><div class="row"><button type="button" class="secondary compact" phx-click={JS.toggle_class("code-wrap", to: "##{@id}")}>Toggle wrapping</button><button type="button" class="secondary compact" data-copy-code>Copy code</button></div></div>
      <textarea class="sr-only" readonly tabindex="-1" aria-hidden="true" data-code-source>{"\n" <> @display_code}</textarea>
      <div class="code-lines" tabindex="0" role="region" aria-label="Source code"><div :for={{tokens, index} <- Enum.with_index(@tokens, 1)} class={"code-line #{if index in @highlight_lines, do: "code-line-highlight", else: ""}"}><span :if={@line_numbers} class="code-number" aria-hidden="true">{index}</span><code><span :for={token <- tokens} class={"syntax-#{token.kind}"}>{token.text}</span></code></div></div>
      <p :if={@truncated} class="small muted code-notice">Preview limited to 100,000 characters. Copy copies this preview.</p><span class="sr-only" role="status" aria-live="polite" data-copy-feedback></span>
    </section>
    """
  end

  @doc "Files grouped by directory using native disclosure and buttons, without claiming ARIA tree-widget keyboard semantics."
  attr(:id, :string, required: true)
  attr(:files, :list, required: true)
  attr(:selected_id, :string, default: nil)
  attr(:on_select, :string, default: nil)

  def file_tree(assigns) do
    assigns =
      assign(
        assigns,
        :groups,
        Enum.group_by(assigns.files, &Path.dirname(&1.path)) |> Enum.sort()
      )

    ~H"""
    <section id={@id} class="card file-navigation" aria-label="Changed files"><div class="section-head"><h3>Changed files</h3><span class="muted small">{length(@files)} files</span></div><p :if={@files == []} class="timeline-empty muted">No changed files.</p>
      <ul class="file-groups"><li :for={{directory, files} <- @groups}><details open><summary><span aria-hidden="true">▱</span> {directory}</summary><ul><li :for={file <- files}><button :if={@on_select} type="button" phx-click={@on_select} phx-value-file-id={file.id} aria-pressed={@selected_id == file.id} class="file-select"><span>{Path.basename(file.path)}</span><span class={"change-label change-#{file.status}"}>{file.status}</span></button><span :if={!@on_select} class="file-select"><span>{Path.basename(file.path)}</span><span class="change-label">{file.status}</span></span></li></ul></details></li></ul>
    </section>
    """
  end

  @doc "Unified before/after review for small text files. Native line numbers remain explicit; no arbitrary patch text or filesystem path is executed."
  attr(:id, :string, required: true)
  attr(:file, :map, default: nil)

  def diff_viewer(assigns) do
    rows =
      if assigns.file && !Map.get(assigns.file, :binary, false),
        do: Liveforge.Review.diff_rows(assigns.file.before, assigns.file.after),
        else: {:ok, []}

    assigns = assign(assigns, :diff, rows)

    ~H"""
    <section id={@id} class="card diff-viewer" aria-label="File diff"><div class="section-head"><h3>{if @file, do: @file.path, else: "File diff"}</h3><span class="muted small">Unified view</span></div>
      <p :if={!@file} class="timeline-empty muted">Select a changed file to review its diff.</p><p :if={@file && Map.get(@file, :binary, false)} class="timeline-empty muted">Binary content cannot be displayed as a text diff.</p><p :if={@diff == {:error, :too_large}} class="timeline-empty muted">Diff preview is limited to 2,000 lines per side.</p>
      <p :if={@file && !Map.get(@file, :binary, false) && String.ends_with?(@file.before, "\n") != String.ends_with?(@file.after, "\n")} class="code-notice small muted">Final newline differs between the two versions.</p>
      <div :if={@file && !Map.get(@file, :binary, false) && match?({:ok, _}, @diff)} class="diff-lines" tabindex="0" role="region" aria-label="Unified file changes"><p :if={@file.before == @file.after} class="code-notice muted small">No content changes.</p><div :for={row <- elem(@diff, 1)} class={"diff-line diff-#{row.kind}"}><span class="code-number">{row.old || ""}</span><span class="code-number">{row.new || ""}</span><span class="diff-marker" aria-label={case row.kind do :ins -> "Added"; :del -> "Removed"; _ -> "Unchanged" end}>{case row.kind do :ins -> "+"; :del -> "−"; _ -> " " end}</span><code>{row.text}</code></div></div>
    </section>
    """
  end

  @doc "Compact nested trace rows inspired by shadcn Trace patterns. Native details owns disclosure; optional event selection is handled by the caller."
  attr(:id, :string, required: true)
  attr(:entries, :list, required: true)
  attr(:on_select, :string, default: nil)

  attr(:context_token, :string, default: nil)

  def trace(assigns) do
    ~H"""
    <section id={@id} class="card trace" aria-label="Execution trace"><div class="section-head"><h3>Execution trace</h3><span class="muted small">Correlated activity</span></div><p :if={@entries == []} class="timeline-empty muted">No trace entries yet.</p><ul class="trace-rows"><.trace_entry :for={entry <- @entries} entry={entry} prefix={@id} on_select={@on_select} context_token={@context_token}/></ul></section>
    """
  end

  attr(:entry, :map, required: true)
  attr(:prefix, :string, required: true)
  attr(:on_select, :string, default: nil)

  attr(:context_token, :string, default: nil)

  defp trace_entry(assigns) do
    ~H"""
    <li><details id={"#{@prefix}-#{@entry.id}"} open={@entry.status in ["failed", "running"]}><summary><span aria-hidden="true">◇</span><span class="trace-title">{@entry.title}</span><span class="mono muted small">{Map.get(@entry, :duration_ms, 0)} ms</span><.status status={@entry.status}/></summary><div class="trace-detail"><p class="muted small">{@entry.description}</p><div class="row"><span class="mono small muted">{@entry.id}</span><button :if={@on_select && Map.get(@entry, :event_id)} type="button" class="secondary compact" phx-click={@on_select} phx-value-event-id={@entry.event_id} phx-value-context-token={@context_token}>Inspect event</button></div><.code_block :if={Map.get(@entry, :detail, "") != ""} id={"#{@prefix}-#{@entry.id}-detail"} code={@entry.detail} language="text" line_numbers={false}/><ul :if={Map.get(@entry, :children, []) != []} class="trace-rows nested"><.trace_entry :for={child <- @entry.children} entry={child} prefix={@prefix} on_select={@on_select} context_token={@context_token}/></ul></div></details></li>
    """
  end
end
