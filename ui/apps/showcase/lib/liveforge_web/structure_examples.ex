defmodule LiveforgeWeb.StructureExamples do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeUI.StructureComponents
  import LiveforgeUI.InputComponents
  import LiveforgeUI.DisplayComponents, only: [badge: 1]
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  alias LiveforgeUI.InteractiveComponents

  attr(:name, :string, required: true)
  attr(:variant, :string, required: true)
  attr(:values, :map, required: true)
  attr(:interactive, :boolean, default: false)
  attr(:example_id, :string, required: true)

  def example(%{name: "alert"} = assigns) do
    ~H"""
    <.alert id={@example_id} title={if @variant == "danger", do: "Verification needs attention", else: "Review before publishing"}
      tone={if @variant in ~w(info success warning danger), do: @variant, else: "neutral"}>
      <:icon>◇</:icon>
      <p>{if @variant == "danger", do: "One regression check failed. Inspect the report before continuing.", else: "Changes are ready for review. Publishing remains a separate action."}</p>
      <:actions><a class="interactive-trigger" href="/gallery/verification_checks">View report</a></:actions>
    </.alert>
    """
  end

  def example(%{name: "breadcrumb"} = assigns) do
    ~H"""
    <.breadcrumb id={@example_id} items={case @variant do "single" -> [{"Components", nil}]; "long" -> [{"Workspace", "/factory"}, {"Execution and review components", "/gallery"}, {"Verification report and artifact history", nil}]; _ -> [{"Workspace", "/factory"}, {"Components", "/gallery"}, {"Button", nil}] end}/>
    """
  end

  def example(%{name: "toggle_group"} = assigns) do
    assigns = assign(assigns, :multiple, assigns.variant == "multiple")

    ~H"""
    <form class="primitive-demo" id={@example_id <> "-form"} phx-change={if @interactive, do: "primitive_change"}>
      <.toggle_group id={@example_id} name={if @multiple, do: "primitives[channels]", else: "primitives[layout]"}
        label={if @multiple, do: "Visible output channels", else: "Record layout"}
        options={if @multiple, do: [{"Stdout", "stdout"}, {"Stderr", "stderr"}, {"Events", "events"}], else: [{"List", "list"}, {"Board", "board"}, {"Compact", "compact"}]}
        value={if @multiple, do: @values["channels"], else: @values["layout"]} multiple={@multiple}
        disabled={@variant == "disabled"} help="Choose how records are presented."
        error={if @variant == "invalid", do: "Review your selection."}/>
      <p class="muted small">Current value: <span data-primitive-current>{if @multiple, do: Enum.join(@values["channels"], ", "), else: @values["layout"]}</span></p>
    </form>
    """
  end

  def example(%{name: "field_group"} = assigns) do
    ~H"""
    <form class="primitive-demo" id={@example_id <> "-form"} phx-change={if @interactive, do: "primitive_change"} phx-submit={if @interactive, do: "primitive_save"}>
      <.field_group id={@example_id} label="Workspace defaults" help="Defaults applied to new tasks."
        disabled={@variant == "disabled"} error={if @variant == "invalid", do: "Review these defaults."}>
        <.input_field id={@example_id <> "-name"} name="primitives[name]" label="Workspace name" value={@values["name"]}/>
        <.select_field id={@example_id <> "-profile"} name="primitives[profile]" label="Execution profile" value={@values["profile"]} options={[{"Balanced", "balanced"}, {"Fast feedback", "fast"}, {"Thorough review", "thorough"}]}/>
      </.field_group>
    </form>
    """
  end

  def example(%{name: "scroll_area"} = assigns) do
    ~H"""
    <.scroll_area id={@example_id} label="Verification activity" orientation={if @variant == "horizontal", do: "horizontal", else: "vertical"} size={if @variant == "horizontal", do: "auto", else: "sm"}>
      <ol :if={@variant != "horizontal"} class="structure-scroll-content">
        <li :for={i <- 1..12}>Check {i} · {Enum.at(["Token expiry verified", "Session refresh passed", "Operator approval recorded"], rem(i - 1, 3))}</li>
      </ol>
      <div :if={@variant == "horizontal"} class="structure-scroll-wide"><div>Plan prepared</div><div>Changes verified</div><div>Review requested</div></div>
    </.scroll_area>
    """
  end

  def example(%{name: "table"} = assigns) do
    rows =
      if assigns.variant == "empty",
        do: [],
        else: [
          %{name: "Token refresh", status: "Verified", duration: "42 ms"},
          %{name: "Session recovery", status: "Needs review", duration: "183 ms"},
          %{name: "Request validation", status: "Verified", duration: "28 ms"}
        ]

    assigns = assign(assigns, :rows, rows)

    ~H"""
    <.table id={@example_id} caption="Verification checks" rows={@rows} class={@variant == "wide" && "structure-table-wide"}>
      <:col :let={row} label="Check" row_header>{row.name}</:col>
      <:col :let={row} label="Status"><.badge>{row.status}</.badge></:col>
      <:col :let={row} label="Duration" align="right">{row.duration}</:col>
    </.table>
    """
  end

  def example(%{name: "sheet"} = assigns) do
    ~H"""
    <.sheet id={@example_id} side={if @variant in ~w(left bottom), do: @variant, else: "right"} disabled={@variant == "disabled"}>
      <:trigger>Inspect execution defaults</:trigger>
      <:title>Execution defaults</:title>
      <p class="muted small">Profile settings for this sample workspace.</p>
      <.field_group id={@example_id <> "-group"} label="Review policy" help="Changes require an operator review.">
        <.input_field id={@example_id <> "-workspace"} name="workspace" label="Workspace" value="Verification workspace" readonly/>
        <.select_field id={@example_id <> "-profile"} name="profile" label="Profile" value="balanced" options={[{"Balanced", "balanced"}, {"Fast feedback", "fast"}]}/>
      </.field_group>
      <:footer><.shared_button variant="outline" phx-click={InteractiveComponents.close_dialog(@example_id)}>Close</.shared_button></:footer>
    </.sheet>
    """
  end
end
