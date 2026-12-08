defmodule LiveforgeWeb.PrimitiveExamples do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeUI.InputComponents
  import LiveforgeUI.CardComponents
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  alias Liveforge.PrimitivesDemo

  @examples [
    {"button", "Button"},
    {"card", "Card"},
    {"form_field", "Input"},
    {"textarea", "Textarea"},
    {"select", "Native select"},
    {"checkbox", "Checkbox"},
    {"radio_group", "Radio group"},
    {"switch", "Switch"},
    {"combobox", "Combobox"},
    {"dialog", "Dialog"},
    {"dropdown_menu", "Dropdown menu"},
    {"popover", "Popover"},
    {"tooltip", "Tooltip"},
    {"tabs", "Tabs"},
    {"accordion", "Accordion"},
    {"badge", "Badge"},
    {"avatar", "Avatar"},
    {"separator", "Separator"},
    {"progress", "Progress"},
    {"skeleton", "Skeleton"},
    {"empty_state", "Empty state"},
    {"pagination", "Pagination"},
    {"alert", "Alert"},
    {"breadcrumb", "Breadcrumb"},
    {"toggle_group", "Toggle group"},
    {"field_group", "Field group"},
    {"scroll_area", "Scroll area"},
    {"table", "Table"},
    {"sheet", "Sheet"},
    {"alert_dialog", "Alert dialog"},
    {"button_group", "Button group"},
    {"input_group", "Input group"},
    {"slider", "Slider"}
  ]
  def examples, do: @examples ++ LiveforgeWeb.ExtensionExamples.examples()
  def names, do: Enum.map(examples(), &elem(&1, 0))

  def values_for(name, variant) do
    values = PrimitivesDemo.defaults()

    case {name, variant} do
      {"combobox", "multiple_empty"} ->
        Map.put(values, "output_channels", [])

      {"combobox", "multiple_limit"} ->
        Map.put(values, "output_channels", ["stdout", "stderr", "events"])

      {"slider", "minimum"} ->
        Map.put(values, "parallelism", "1")

      {"slider", "maximum"} ->
        Map.put(values, "parallelism", "8")

      {"pagination", "middle"} ->
        Map.put(values, "page", "5")

      {"pagination", "last"} ->
        Map.put(values, "page", "10")

      {"tabs", "activity"} ->
        Map.put(values, "tab", "activity")

      {"checkbox", "checked"} ->
        Map.put(values, "acknowledged", "true")

      {"switch", "unchecked"} ->
        Map.put(values, "enabled", "false")

      {"form_field", "email"} ->
        Map.put(values, "name", "operator@example.com")

      {"form_field", "password"} ->
        Map.put(values, "name", "")

      _ ->
        values
    end
  end

  attr(:name, :string, required: true)
  attr(:variant, :string, default: "default")
  attr(:values, :map, default: nil)
  attr(:errors, :map, default: %{})
  attr(:notice, :string, default: nil)
  attr(:interactive, :boolean, default: false)

  def specimen(assigns) do
    values = assigns.values || values_for(assigns.name, assigns.variant)

    assigns =
      assign(assigns, values: values, example_id: "primitive-#{assigns.name}-#{assigns.variant}")

    ~H"""
    <.example name={@name} variant={@variant} values={@values} errors={@errors} notice={@notice}
      interactive={@interactive} example_id={@example_id} />
    """
  end

  defp example(%{name: "button"} = assigns) do
    assigns =
      assign(assigns, :button, LiveforgeWeb.BrandFixtures.fixture("button", assigns.variant))

    ~H"""
    <div class="primitive-buttons">
      <.shared_button {@button}>
        <span :if={@variant == "icon-only"} aria-hidden="true">⚙</span>
        <span :if={@variant != "icon-only"}>Continue</span>
      </.shared_button>
    </div>
    """
  end

  defp example(%{name: "card"} = assigns) do
    ~H"""
    <.card id={@example_id} title={if @variant != "plain", do: "Execution profile"}
      description={if @variant != "plain", do: "Choose the defaults used for new tasks."}
      padding={if @variant == "compact", do: "sm", else: "md"}>
      <:header :if={@variant == "slots"}><span class="muted small">Shared header content</span></:header>
      <p>A compact surface for related content and actions.</p>
      <:footer :if={@variant != "plain"}>
        <.shared_button variant="outline">Configure</.shared_button>
      </:footer>
    </.card>
    """
  end

  defp example(%{name: name} = assigns)
       when name in ~w(combobox dialog dropdown_menu popover tooltip tabs accordion) do
    ~H"""
    <LiveforgeWeb.InteractiveExamples.example name={@name} variant={@variant} values={@values}
      interactive={@interactive} example_id={@example_id} />
    """
  end

  defp example(%{name: name} = assigns)
       when name in ~w(badge avatar separator progress skeleton empty_state pagination) do
    ~H"""
    <LiveforgeWeb.DisplayExamples.example name={@name} variant={@variant} values={@values} interactive={@interactive} example_id={@example_id}/>
    """
  end

  defp example(%{name: name} = assigns)
       when name in ~w(alert breadcrumb toggle_group field_group scroll_area table sheet) do
    ~H"""
    <LiveforgeWeb.StructureExamples.example name={@name} variant={@variant} values={@values} interactive={@interactive} example_id={@example_id}/>
    """
  end

  defp example(%{name: name} = assigns)
       when name in ~w(alert_dialog button_group input_group slider) do
    ~H"""
    <LiveforgeWeb.ControlExamples.example name={@name} variant={@variant} values={@values} interactive={@interactive} example_id={@example_id} notice={@notice}/>
    """
  end

  defp example(%{name: name} = assigns)
       when name in [
              "collapsible",
              "copy_button",
              "keycap",
              "meter",
              "relative_time",
              "toggle",
              "toolbar",
              "sidebar",
              "command_menu",
              "context_menu",
              "resizable",
              "toast",
              "tree_view",
              "message",
              "composer",
              "form_control",
              "error_summary",
              "number_input",
              "password_input",
              "date_field",
              "date_range",
              "tag_input",
              "file_upload"
            ] do
    ~H"""
    <LiveforgeWeb.ExtensionExamples.example name={@name} variant={@variant} example_id={@example_id}/>
    """
  end

  defp example(assigns) do
    disabled = assigns.variant == "disabled"
    readonly = assigns.variant == "readonly"

    error =
      if assigns.variant == "invalid", do: "Review this value.", else: assigns.errors["name"]

    assigns = assign(assigns, disabled: disabled, readonly: readonly, field_error: error)

    ~H"""
    <form id={@example_id <> "-form"} class="primitive-demo"
      phx-change={if @interactive, do: "primitive_change"} phx-submit={if @interactive, do: "primitive_save"}>
      <.input_field :if={@name == "form_field"} id={@example_id} name="primitives[name]" label={input_label(@variant)}
        type={input_type(@variant)} value={@values["name"]}
        placeholder="Workspace name" help="A name used in the workspace."
        error={@field_error} disabled={@disabled} readonly={@readonly} required maxlength="80" />
      <.textarea_field :if={@name == "textarea"} id={@example_id} name="primitives[notes]" label="Notes"
        value={@values["notes"]} placeholder="Describe the task…" rows="3" maxlength="500"
        help="Up to 500 characters." error={if @variant == "invalid", do: "Enter more detail."}
        disabled={@disabled} readonly={@readonly} />
      <.select_field :if={@name == "select"} id={@example_id} name="primitives[profile]" label="Execution profile"
        value={@values["profile"]} options={[{"Balanced", "balanced"}, {"Fast feedback", "fast"}, {"Thorough review", "thorough"}]}
        help="Choose the default execution profile." disabled={@disabled}
        error={if @variant == "invalid", do: "Choose a profile."} />
      <.checkbox_field :if={@name == "checkbox"} id={@example_id} name="primitives[acknowledged]"
        label="Include verification report" checked={@values["acknowledged"] == "true"}
        help="Attach a summary of completed checks." disabled={@disabled}
        error={if @variant == "invalid", do: "Confirm your choice."} />
      <.radio_group :if={@name == "radio_group"} id={@example_id} name="primitives[mode]" label="Review policy"
        value={@values["mode"]} options={[{"Require review", "review"}, {"Automatic checks", "automatic"}]}
        help="Choose one policy." disabled={@disabled} required
        error={if @variant == "invalid", do: "Choose a policy."} />
      <.switch_field :if={@name == "switch"} id={@example_id} name="primitives[enabled]"
        label="Run alerts" checked={@values["enabled"] == "true"}
        help="Notify when a run needs attention." disabled={@disabled}
        error={if @variant == "invalid", do: "Review this preference."} />
      <div :if={@interactive} class="primitive-save">
        <.shared_button type="submit" disabled={@disabled or @readonly}>Apply preview</.shared_button>
        <p :if={@notice} role="status">{@notice}</p>
      </div>
      <p :if={@interactive} class="muted">
        Current value: <span data-primitive-current>{current_value(@name, @values)}</span>
      </p>
    </form>
    """
  end

  defp input_type("email"), do: "email"
  defp input_type("password"), do: "password"
  defp input_type(_), do: "text"
  defp input_label("email"), do: "Email address"
  defp input_label("password"), do: "Password"
  defp input_label(_), do: "Workspace name"

  defp current_value("form_field", values), do: values["name"]
  defp current_value("textarea", values), do: values["notes"]
  defp current_value("select", values), do: values["profile"]
  defp current_value("checkbox", values), do: values["acknowledged"]
  defp current_value("radio_group", values), do: values["mode"]
  defp current_value("switch", values), do: values["enabled"]
end
