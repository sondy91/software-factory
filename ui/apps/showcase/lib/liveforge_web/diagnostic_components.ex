defmodule LiveforgeWeb.DiagnosticComponents do
  @moduledoc "Accessible, caller-reported test results and stack traces."
  use Phoenix.Component
  alias Liveforge.Diagnostics

  attr(:id, :string, required: true)
  attr(:data, :map, default: %{})
  attr(:filter, :string, default: "all")
  attr(:filter_event, :string, default: nil)

  def test_results(assigns) do
    snapshot = Diagnostics.test_results(assigns.data)
    filter = Diagnostics.test_filter(assigns.data, "all", %{"filter" => assigns.filter})

    assigns =
      assign(assigns,
        snapshot: snapshot,
        filter: filter,
        suites: Diagnostics.filter_tests(snapshot.suites, filter)
      )

    ~H"""
    <section id={@id} class="diagnostics" aria-label="Test results">
      <header class="diagnostics-header"><div><p class="diagnostics-kicker">TEST RUN</p><h3>Test results</h3><p>Caller-reported results</p></div><span class={["diagnostics-status", "is-#{@snapshot.status}"]}>{label(@snapshot.status)}</span></header>
      <div class="diagnostics-counts" aria-label="Test counts"><span :for={status <- [:passed, :failed, :skipped, :running, :unknown]}><strong>{@snapshot.counts[status]}</strong> {label(status)}</span></div>
      <p :if={@snapshot.invalid} class="diagnostics-notice">Some results were invalid, duplicated, or exceeded the display limit.</p>
      <div class="diagnostics-filters" aria-label="Filter tests"><span>Filter:</span><button :for={filter <- ~w(all failed passed skipped running unknown)} type="button" phx-click={@filter_event} phx-value-filter={filter} disabled={is_nil(@filter_event)} aria-pressed={to_string(@filter == filter)}>{String.capitalize(filter)}</button></div>
      <p :if={@snapshot.suites == []} class="diagnostics-empty">No test results supplied.</p>
      <p :if={@snapshot.suites != [] and @suites == []} class="diagnostics-empty">No tests match this filter.</p>
      <div class="diagnostics-list"><details :for={suite <- @suites} class="diagnostics-suite" open><summary><strong>{suite.name}</strong><span class={["diagnostics-status", "is-#{suite.status}"]}>{label(suite.status)}</span></summary><ul><li :for={test <- suite.tests}><details><summary><span class={["diagnostics-dot", "is-#{test.status}"]} aria-hidden="true"></span><span>{test.name}</span><span class="diagnostics-meta">{test.duration}</span><span class={["diagnostics-status", "is-#{test.status}"]}>{label(test.status)}</span></summary><pre :if={test.error != ""}><code>{test.error}</code></pre><p :if={test.error == ""} class="diagnostics-meta">No failure details supplied.</p></details></li></ul></details></div>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:data, :map, default: %{})
  attr(:selected_frame, :string, default: nil)
  attr(:select_event, :string, default: nil)

  def stack_trace(assigns) do
    snapshot = Diagnostics.stack_trace(assigns.data)

    selected =
      Diagnostics.select_frame(assigns.data, nil, %{"frame_id" => assigns.selected_frame})

    frame = Enum.find(snapshot.frames, &(&1.id == selected))

    assigns =
      assign(assigns,
        snapshot: snapshot,
        selected: selected,
        frame: frame,
        app_frames: Enum.reject(snapshot.frames, & &1.framework),
        framework_frames: Enum.filter(snapshot.frames, & &1.framework)
      )

    ~H"""
    <section id={@id} class="diagnostics" aria-label="Stack trace">
      <header class="diagnostics-header"><div><p class="diagnostics-kicker">ERROR DETAILS</p><h3>Stack trace</h3></div></header>
      <p class="diagnostics-error">{@snapshot.error}</p>
      <p :if={@snapshot.invalid} class="diagnostics-notice">Some frames were invalid, duplicated, or exceeded the display limit.</p>
      <p :if={@snapshot.frames == []} class="diagnostics-empty">No stack frames supplied.</p>
      <div :if={@snapshot.frames != []} class="diagnostics-stack">
        <div><ul class="diagnostics-frames"><li :for={frame <- @app_frames}><button type="button" phx-click={@select_event} phx-value-frame_id={frame.id} disabled={is_nil(@select_event)} aria-pressed={to_string(@selected == frame.id)}><strong>{frame.function}</strong><span>{frame.file}<%= if frame.line, do: ":#{frame.line}" %></span></button></li></ul>
          <LiveforgeUI.UtilityPrimitives.collapsible :if={@framework_frames != []} id={@id <> "-framework"} class="diagnostics-framework" label={"Framework frames (#{length(@framework_frames)})"}><ul class="diagnostics-frames"><li :for={frame <- @framework_frames}><button type="button" phx-click={@select_event} phx-value-frame_id={frame.id} disabled={is_nil(@select_event)} aria-pressed={to_string(@selected == frame.id)}><strong>{frame.function}</strong><span>{frame.file}<%= if frame.line, do: ":#{frame.line}" %></span></button></li></ul></LiveforgeUI.UtilityPrimitives.collapsible>
        </div>
        <div class="diagnostics-source"><h4>Selected frame</h4><p :if={is_nil(@frame)} class="diagnostics-meta">Select a frame to view its supplied snippet.</p><%= if @frame do %><p class="diagnostics-meta">{@frame.file}<%= if @frame.line, do: ":#{@frame.line}" %></p><pre :if={@frame.snippet != ""}><code>{@frame.snippet}</code></pre><p :if={@frame.snippet == ""} class="diagnostics-meta">No snippet supplied.</p><% end %></div>
      </div>
    </section>
    """
  end

  defp label(:passed), do: "Passed"
  defp label(:failed), do: "Failed"
  defp label(:running), do: "Running"
  defp label(:skipped), do: "Skipped"
  defp label(_), do: "Unknown"
end
