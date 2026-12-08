defmodule LiveforgeWeb.NavigationComponents do
  @moduledoc "Petal navigation and execution settings specimens. See docs/NAVIGATION.md for host wiring."
  use Phoenix.Component
  import LiveforgeUI.ControlPrimitives, only: [button_group: 1]
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  import LiveforgeUI.StructureComponents, only: [field_group: 1, alert: 1]
  alias Liveforge.Navigation
  alias PetalComponents.{Command, Input}
  import LiveforgeUI.ChoiceComponents, only: [combobox_field: 1]

  def attributes("command_palette", variant) do
    %{
      id: "navigation-palette",
      commands: if(variant == "empty", do: [], else: Navigation.commands()),
      inline: variant != "dialog"
    }
  end

  def attributes("advanced_forms", variant) do
    values =
      if variant == "invalid",
        do: Map.put(Navigation.defaults(), "concurrency", "12"),
        else: Navigation.defaults()

    {values, errors} = Navigation.validate(values)

    %{
      id: "navigation-settings",
      values: values,
      errors: errors,
      readonly: variant == "readonly",
      notice: "Changes are a local preview."
    }
  end

  def attributes(_, _), do: %{}

  attr(:id, :string, required: true)
  attr(:commands, :list, default: [])
  attr(:inline, :boolean, default: true)

  def command_palette(assigns) do
    ~H"""
    <section class="petal-scope navigation-scope" aria-label="Navigation palette">
      <div class="navigation-intro"><span class="eyebrow">NAVIGATION</span><h3>Find your way</h3><p>Search local pages. These commands do not run tools.</p></div>
      <Command.command_trigger :if={!@inline} dialog_id={@id} label="Search pages" />
      <Command.command :if={@inline} id={@id} loop>
        <.palette_content commands={@commands} />
      </Command.command>
      <dialog :if={!@inline} id={@id} class="pc-command-dialog" phx-hook="PetalCommandDialog" data-shortcut="k" data-reset-on-close="true" aria-label="Search pages">
        <Command.command id={"#{@id}-palette"} loop>
          <.palette_content commands={@commands} />
        </Command.command>
      </dialog>
    </section>
    """
  end

  attr(:commands, :list, required: true)

  defp palette_content(assigns) do
    ~H"""
    <Command.command_input placeholder="Search pages…" aria-label="Search pages" />
    <Command.command_list label="Pages">
      <p :if={@commands == []} class="navigation-empty">No pages are available in this view.</p>
      <Command.command_empty :if={@commands != []}>No matching pages. Try another search.</Command.command_empty>
      <Command.command_group :if={@commands != []} heading="Pages">
        <Command.command_item :for={item <- @commands} value={item.label} disabled={!item.enabled} phx-click="navigation_go" phx-value-id={item.id}>
          <span><strong>{item.label}</strong><small>{item.detail}</small></span><span :if={!item.enabled} class="navigation-tag">Unavailable</span>
        </Command.command_item>
      </Command.command_group>
    </Command.command_list>
    """
  end

  attr(:id, :string, required: true)
  attr(:values, :map, default: %{})
  attr(:errors, :map, default: %{})
  attr(:readonly, :boolean, default: false)
  attr(:notice, :string, default: "Changes are a local preview.")

  def advanced_forms(assigns) do
    assigns = assign(assigns, :selected_model, Navigation.model(assigns.values["model"]))

    ~H"""
    <section id={@id} class="petal-scope navigation-scope settings-card" aria-label="Execution settings">
      <div class="navigation-intro"><span class="eyebrow">CONFIGURATION PREVIEW</span><h3>Execution settings</h3><p>Choose a fictional model and set local guardrails. No provider is contacted.</p></div>
      <p :if={@readonly} class="navigation-notice">This preview is read-only.</p>
      <form id={"#{@id}-form"} phx-change="navigation_validate" phx-submit="navigation_save">
        <.field_group id={@id <> "-profile-group"} label="Execution profile" disabled={@readonly}>
          <div class="settings-field">
            <.combobox_field id={"#{@id}-model"} name="settings[model]" value={@values["model"]} options={Navigation.options()} disabled={@readonly} error={@errors["model"]} label="Model" placeholder="Select a model" no_results_text="No matching models" />
            <small :if={@selected_model}>Provider: {@selected_model.provider} · Tools: {if @selected_model.tools, do: "supported", else: "unsupported"} · Reasoning: {if @selected_model.reasoning, do: "supported", else: "unsupported"}</small>

          </div>
          <div class="settings-grid">
            <div class="settings-field"><label for={"#{@id}-reasoning"}>Reasoning</label><Input.input type="select" id={"#{@id}-reasoning"} name="settings[reasoning]" value={@values["reasoning"]} aria-invalid={if @errors["reasoning"], do: "true"} aria-describedby={@errors["reasoning"] && "#{@id}-reasoning-error"} options={[{"Off", "off"}, {"Standard", "standard"}, {"Deep", "deep"}]} /><.error id={"#{@id}-reasoning-error"} text={@errors["reasoning"]} /></div>
            <div class="settings-field"><label for={"#{@id}-tools"}>Tools</label><Input.input type="select" id={"#{@id}-tools"} name="settings[tools]" value={@values["tools"]} aria-invalid={if @errors["tools"], do: "true"} aria-describedby={@errors["tools"] && "#{@id}-tools-error"} options={[{"Enabled", "enabled"}, {"Disabled", "disabled"}]} /><.error id={"#{@id}-tools-error"} text={@errors["tools"]} /></div>
            <div class="settings-field"><label for={"#{@id}-concurrency"}>Max concurrent tasks</label><Input.input type="number" id={"#{@id}-concurrency"} name="settings[concurrency]" value={@values["concurrency"]} aria-invalid={if @errors["concurrency"], do: "true"} aria-describedby={@errors["concurrency"] && "#{@id}-concurrency-error"} min="1" max="8" /><.error id={"#{@id}-concurrency-error"} text={@errors["concurrency"]} /></div>
            <div class="settings-field"><label for={"#{@id}-approval"}>Approval</label><Input.input type="select" id={"#{@id}-approval"} name="settings[approval]" value={@values["approval"]} aria-invalid={if @errors["approval"], do: "true"} aria-describedby={@errors["approval"] && "#{@id}-approval-error"} options={[{"Ask when needed", "ask"}, {"Always ask", "always"}]} /><.error id={"#{@id}-approval-error"} text={@errors["approval"]} /></div>
          </div>
          <div class="settings-actions"><.button_group id={@id <> "-actions"} label="Execution settings actions"><.shared_button type="submit">Save preview</.shared_button><.shared_button type="button" variant="outline" phx-click="navigation_reset">Reset</.shared_button></.button_group></div>
        </.field_group>
      </form>
      <.alert id={@id <> "-notice"} title="Preview status" announcement="polite" class="navigation-notice">{@notice}</.alert>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:text, :string, default: nil)

  defp error(assigns) do
    ~H"""
    <small :if={@text} id={@id} class="navigation-error" role="alert">{@text}</small>
    """
  end

  @doc "Handle demo events; host initializes navigation_values/errors/saved/notice/readonly assigns."
  def handle_demo_event("navigation_go", %{"id" => id}, socket) do
    case Navigation.path(id) do
      nil -> {:noreply, socket}
      path -> {:noreply, Phoenix.LiveView.push_navigate(socket, to: path)}
    end
  end

  def handle_demo_event(event, params, socket)
      when event in ~w(navigation_validate navigation_save) do
    if socket.assigns.navigation_readonly do
      {:noreply, socket}
    else
      {values, errors} =
        Navigation.validate(if(is_map(params), do: params["settings"], else: nil))

      saved = event == "navigation_save" and map_size(errors) == 0

      notice =
        cond do
          saved -> "Preview settings saved locally."
          event == "navigation_save" -> "Please fix the highlighted settings."
          true -> "Changes are a local preview."
        end

      socket =
        assign(socket,
          navigation_values: values,
          navigation_errors: errors,
          navigation_notice: notice
        )

      {:noreply, if(saved, do: assign(socket, :navigation_saved, values), else: socket)}
    end
  end

  def handle_demo_event("navigation_reset", _, socket) do
    if socket.assigns.navigation_readonly do
      {:noreply, socket}
    else
      {:noreply,
       assign(socket,
         navigation_values: Navigation.defaults(),
         navigation_saved: Navigation.defaults(),
         navigation_errors: %{},
         navigation_notice: "Preview reset to defaults."
       )}
    end
  end

  def handle_demo_event(_, _, socket), do: {:noreply, socket}
end
