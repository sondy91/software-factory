defmodule LiveforgeWeb.WorkspaceComponents do
  @moduledoc "Two-pane sample workspace built on Petal's resizable primitive."
  use Phoenix.Component
  alias Liveforge.Workspace
  alias LiveforgeUI.UtilityPrimitives, as: Resizable
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:orientation, :string, default: "horizontal", values: ["horizontal", "vertical"])
  attr(:status, :atom, default: :ready, values: [:ready, :empty])
  attr(:on_resize, :string, default: "workspace_resize")
  attr(:on_reset, :string, default: "workspace_reset")
  attr(:receipt, :string, default: nil)
  attr(:context_token, :string, default: nil)
  attr(:title, :string, default: "Workspace")
  attr(:subtitle, :string, default: "Inspect a sample implementation alongside its run output.")
  attr(:primary_title, :string, default: "Implementation")
  attr(:primary_meta, :string, default: "sample.ex")
  attr(:secondary_title, :string, default: "Run output")
  attr(:secondary_meta, :string, default: "Sample trace")
  attr(:separator_label, :string, default: "Resize implementation and run output")
  slot(:primary)
  slot(:secondary)

  def resizable_workspace(assigns) do
    assigns =
      assigns
      |> assign(:safe_id, Workspace.id(assigns.id))
      |> assign(
        :safe_orientation,
        if(assigns.orientation == "vertical", do: "vertical", else: "horizontal")
      )
      |> assign(:resize_event, Workspace.event(assigns.on_resize, "workspace_resize"))
      |> assign(:reset_event, Workspace.event(assigns.on_reset, "workspace_reset"))
      |> assign(:safe_receipt, Workspace.text(assigns.receipt, nil))
      |> assign(:safe_token, Workspace.context_token(assigns.context_token))

    ~H"""
    <section id={@safe_id} class="resize-workspace" aria-labelledby={@safe_id <> "-title"}>
      <header class="resize-workspace-header">
        <div><p class="resize-workspace-kicker">DEVELOPER TOOLS</p><h3 id={@safe_id <> "-title"}>{@title}</h3><p>{@subtitle}</p></div>
        <button type="button" phx-click={JS.push(@reset_event, value: %{id: @safe_id <> "-group", context_token: @safe_token})}>Reset layout</button>
      </header>
      <p :if={@safe_receipt} class="resize-workspace-receipt" role="status">{@safe_receipt}</p>
      <p class="resize-workspace-hint">Drag the divider or use arrow keys. Shift moves farther; Home and End move to the limits.</p>
      <Resizable.split_group id={@safe_id <> "-group"} orientation={@safe_orientation} on_resize={@resize_event} data-context-token={@safe_token} class="resize-workspace-group">
        <Resizable.split_panel id={@safe_id <> "-code"} size={60} min={20} max={80} class="resize-workspace-panel">
          <section aria-labelledby={@safe_id <> "-code-title"} class="resize-workspace-pane">
            <header><h4 id={@safe_id <> "-code-title"}>{@primary_title}</h4><span>{@primary_meta}</span></header>
            <%= if @primary != [] do %>{render_slot(@primary)}<% else %>
              <p :if={@status == :empty} class="resize-workspace-empty">No implementation selected.</p>
              <pre :if={@status != :empty}><code>{"defmodule Build do\n  def run(changes) do\n    changes\n    |> validate()\n    |> report()\n  end\nend"}</code></pre>
            <% end %>
          </section>
        </Resizable.split_panel>
        <Resizable.split_handle id={@safe_id <> "-divider"} orientation={@safe_orientation} controls={@safe_id <> "-code"} value={60} min={20} max={80} label={@separator_label} />
        <Resizable.split_panel id={@safe_id <> "-output"} size={40} min={20} max={80} class="resize-workspace-panel">
          <section aria-labelledby={@safe_id <> "-output-title"} class="resize-workspace-pane">
            <header><h4 id={@safe_id <> "-output-title"}>{@secondary_title}</h4><span>{@secondary_meta}</span></header>
            <%= if @secondary != [] do %>{render_slot(@secondary)}<% else %>
              <p :if={@status == :empty} class="resize-workspace-empty">No run output yet.</p>
              <div :if={@status != :empty} class="resize-workspace-log"><p><time>10:42:01</time> Build started</p><p><time>10:42:02</time> Validated 3 changes</p><p><time>10:42:03</time> Checks passed</p><p class="resize-workspace-trace">Trace · build.run → validate → report</p></div>
            <% end %>
          </section>
        </Resizable.split_panel>
      </Resizable.split_group>
    </section>
    """
  end
end
