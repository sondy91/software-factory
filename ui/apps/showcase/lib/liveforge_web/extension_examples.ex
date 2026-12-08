defmodule LiveforgeWeb.ExtensionExamples do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeUI.UtilityPrimitives
  import LiveforgeUI.FormPrimitives

  def examples,
    do: [
      {"collapsible", "Collapsible"},
      {"copy_button", "Copy button"},
      {"keycap", "Keyboard keycap"},
      {"meter", "Capacity meter"},
      {"relative_time", "Relative time"},
      {"toggle", "Pressed toggle"},
      {"toolbar", "Toolbar"},
      {"sidebar", "Sidebar parts"},
      {"command_menu", "Command menu"},
      {"context_menu", "Context menu"},
      {"resizable", "Resizable panels"},
      {"toast", "Toast region"},
      {"tree_view", "Tree view"},
      {"message", "Message parts"},
      {"composer", "Composer fields"},
      {"form_control", "Phoenix form control"},
      {"error_summary", "Form error summary"},
      {"number_input", "Numeric stepper"},
      {"password_input", "Password reveal"},
      {"date_field", "Date and time input"},
      {"date_range", "Date range"},
      {"tag_input", "Tag input"},
      {"file_upload", "File upload"}
    ]

  def names, do: Enum.map(examples(), &elem(&1, 0))

  def tree_items,
    do: [
      %{
        id: "lib",
        label: "lib",
        children: [
          %{id: "session.ex", label: "session.ex"},
          %{id: "worker.ex", label: "worker.ex"}
        ]
      },
      %{id: "mix.exs", label: "mix.exs"},
      %{id: "private", label: "Restricted", disabled: true}
    ]

  attr(:name, :string, required: true)
  attr(:variant, :string, default: "default")
  attr(:example_id, :string, required: true)

  def example(assigns) do
    assigns =
      assign(assigns,
        disabled: assigns.variant == "disabled",
        error: if(assigns.variant == "invalid", do: "Review this value."),
        orientation: if(assigns.variant == "vertical", do: "vertical", else: "horizontal"),
        preview_form:
          to_form(
            %{"name" => if(assigns.variant == "invalid", do: "", else: "Preview workspace")},
            as: :preview,
            errors: if(assigns.variant == "invalid", do: [name: {"can't be blank", []}], else: [])
          )
      )

    render_example(assigns)
  end

  defp render_example(%{name: "collapsible"} = assigns) do
    ~H"""
    <.collapsible id={@example_id} label="Execution details" open={@variant == "open"}><p>Three checks passed. No external action was performed.</p></.collapsible>
    """
  end

  defp render_example(%{name: "copy_button"} = assigns) do
    ~H"""
    <.copy_button id={@example_id} text="mix test test/session_test.exs" disabled={@disabled}/>
    """
  end

  defp render_example(%{name: "keycap"} = assigns) do
    ~H"""
    <p>Open commands with <.keycap label="Command or Control plus K">⌘ / Ctrl K</.keycap></p>
    """
  end

  defp render_example(%{name: "meter"} = assigns) do
    ~H"""
    <.meter id={@example_id} label="Context capacity" value={if @variant == "full", do: 100, else: 68}/>
    """
  end

  defp render_example(%{name: "relative_time"} = assigns) do
    ~H"""
    <.relative_time datetime={if @variant == "future", do: ~U[2026-12-02 12:15:00Z], else: ~U[2026-12-02 11:45:00Z]} now={~U[2026-12-02 12:00:00Z]}/>
    """
  end

  defp render_example(%{name: "toggle"} = assigns) do
    ~H"""
    <.toggle pressed={@variant == "pressed"} disabled={@disabled}>Follow output</.toggle><p class="muted small">Controlled example. Change the variant or use the interactive lab.</p>
    """
  end

  defp render_example(%{name: "toolbar"} = assigns) do
    ~H"""
    <.toolbar id={@example_id} label="Formatting" orientation={if @variant == "vertical", do: "vertical", else: "horizontal"}><.toggle pressed>Bold</.toggle><.toggle>Italic</.toggle><.toggle disabled>Unavailable</.toggle><.toggle>Code</.toggle></.toolbar>
    """
  end

  defp render_example(%{name: "sidebar"} = assigns) do
    ~H"""
    <.sidebar id={@example_id} label="Example navigation"><:header><strong>Workspace</strong></:header><.sidebar_link href="/foundations" active>Components</.sidebar_link><.sidebar_link href="/foundations/lab">Interactive lab</.sidebar_link><:footer><span class="muted small">Caller-defined routes and branding</span></:footer></.sidebar>
    """
  end

  defp render_example(%{name: "command_menu"} = assigns) do
    ~H"""
    <.command_menu id={@example_id}><.command_item value="Components" href="/foundations">Components</.command_item><.command_item value="Lab" href="/foundations/lab">Interactive lab</.command_item><.command_item value="Unavailable" disabled>Unavailable</.command_item></.command_menu>
    """
  end

  defp render_example(%{name: "context_menu"} = assigns) do
    ~H"""
    <.context_menu id={@example_id} disabled={@disabled}><:trigger><div class="foundation-upload">Context actions · right-click or Shift+F10</div></:trigger><.menu_group label="Navigation"><.menu_item label="View components" href="/foundations"/><.menu_item label="Open lab" href="/foundations/lab"/></.menu_group><.menu_separator/><.menu_item label="Unavailable" disabled/></.context_menu>
    """
  end

  defp render_example(%{name: "resizable"} = assigns) do
    ~H"""
    <.split_group id={@example_id} orientation={@orientation}><.split_panel id={@example_id <> "-first"}><strong>Source</strong><p>Caller-owned content.</p></.split_panel><.split_handle id={@example_id <> "-handle"} controls={@example_id <> "-first"} label="Resize source and output" orientation={@orientation}/><.split_panel id={@example_id <> "-last"}><strong>Output</strong><p>Resize with pointer or arrow keys.</p></.split_panel></.split_group>
    """
  end

  defp render_example(%{name: "toast"} = assigns) do
    ~H"""
    <.toast_region id={@example_id}/><p>A layout-level mount point for server-pushed feedback.</p><a href="/foundations/lab">Trigger a toast in the lab</a>
    """
  end

  defp render_example(%{name: "tree_view"} = assigns) do
    ~H"""
    <.tree_view id={@example_id} label="Project files" items={if @variant == "empty", do: [], else: tree_items()}/><p class="muted small">Server-controlled selection and expansion are demonstrated in the lab.</p>
    """
  end

  defp render_example(%{name: "message"} = assigns) do
    ~H"""
    <.message role={if @variant == "user", do: "user", else: "assistant"}><:avatar><span aria-hidden="true">◇</span></:avatar><p>The regression check passed. The change is ready for review.</p><:actions><.copy_button id={@example_id <> "-copy"} label="Copy message" text="The regression check passed. The change is ready for review."/></:actions></.message>
    """
  end

  defp render_example(%{name: "composer"} = assigns) do
    ~H"""
    <.composer id={@example_id} disabled={@disabled}><:actions><LiveforgeUI.BrandComponents.shared_button disabled={@disabled}>Send context</LiveforgeUI.BrandComponents.shared_button></:actions></.composer><p class="muted small">Caller wraps these fields in a form. Submit in the interactive lab.</p>
    """
  end

  defp render_example(%{name: "form_control"} = assigns) do
    ~H"""
    <.form_control field={@preview_form[:name]} label="Workspace name" help="Used in navigation." show_errors/>
    """
  end

  defp render_example(%{name: "error_summary"} = assigns) do
    ~H"""
    <.error_summary id={@example_id} errors={if @variant == "empty", do: [], else: [%{id: @example_id <> "-name", message: "Enter a workspace name."}]}/><LiveforgeUI.InputComponents.input_field id={@example_id <> "-name"} name="name" label="Workspace name"/>
    """
  end

  defp render_example(%{name: "number_input"} = assigns) do
    ~H"""
    <.number_input id={@example_id} name="workers" label="Worker limit" value={if @variant == "decimal", do: "1.25", else: "4"} min={if @variant == "decimal", do: "0.25", else: "1"} max="8" step={if @variant == "decimal", do: "0.25", else: "1"} disabled={@disabled} readonly={@variant == "readonly"} error={@error}/>
    """
  end

  defp render_example(%{name: "password_input"} = assigns) do
    ~H"""
    <.password_input id={@example_id} name="password" disabled={@disabled} error={@error} placeholder="Enter your password"/>
    """
  end

  defp render_example(%{name: "date_field"} = assigns) do
    ~H"""
    <.date_field id={@example_id} name="started" label="Start time" type={if @variant == "time", do: "time", else: "date"} value={if @variant == "time", do: "09:30", else: "2026-12-02"} disabled={@disabled}/>
    """
  end

  defp render_example(%{name: "date_range"} = assigns) do
    ~H"""
    <.date_range id={@example_id} name="period" label="Run history window" from="2026-12-01" to="2026-12-02" error={@error} disabled={@disabled}/>
    """
  end

  defp render_example(%{name: "tag_input"} = assigns) do
    ~H"""
    <.tag_input id={@example_id} name="labels" label="Labels" tags={if @variant == "empty", do: [], else: ["authentication", "regression"]}/><a href="/foundations/lab">Edit labels in the interactive lab</a>
    """
  end

  defp render_example(%{name: "file_upload"} = assigns) do
    ~H"""
    <.file_upload id={@example_id}/>
    """
  end
end
