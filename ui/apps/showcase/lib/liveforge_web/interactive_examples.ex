defmodule LiveforgeWeb.InteractiveExamples do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeUI.ChoiceComponents
  import LiveforgeUI.InteractiveComponents
  import LiveforgeUI.DisclosureComponents
  import LiveforgeUI.InputComponents
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]

  attr(:name, :string, required: true)
  attr(:variant, :string, required: true)
  attr(:values, :map, required: true)
  attr(:interactive, :boolean, default: false)
  attr(:example_id, :string, required: true)

  def example(%{name: "combobox"} = assigns) do
    multiple = assigns.variant in ~w(multiple multiple_empty multiple_limit multiple_disabled)
    remote = assigns.variant in ~w(remote remote_disabled)
    assigns = assign(assigns, multiple: multiple, remote: remote)

    ~H"""
    <form id={@example_id <> "-form"} class="primitive-demo" phx-change={if @interactive, do: "primitive_change"} phx-submit={if @interactive, do: "primitive_save"}>
      <.combobox_field id={@example_id} name={cond do @multiple -> "primitives[output_channels]"; @remote -> "primitives[selected_worker]"; true -> "primitives[model]" end}
        label={cond do @multiple -> "Output channels"; @remote -> "Assigned worker"; true -> "Execution profile" end}
        value={cond do @multiple -> @values["output_channels"]; @remote -> @values["selected_worker"]; true -> @values["model"] end}
        options={cond do @variant == "empty" -> []; @multiple -> [{"Stdout", "stdout"}, {"Stderr", "stderr"}, {"Events", "events"}, {"Metrics", "metrics"}]; @remote -> Liveforge.ChoiceDemo.option(@values["selected_worker"]); true -> [{"Balanced", "balanced"}, {"Fast feedback", "fast"}, {"Thorough review", "thorough"}] end}
        multiple={@multiple} max_items={if @multiple, do: 3} remote_event={if @remote, do: "primitive_search_workers"}
        help={cond do @multiple -> "Choose up to three channels. Remove every chip to clear."; @remote -> "Search auth or test. Try zzzz for no results, or offline for a recoverable error."; true -> "Type to search profiles." end}
        error={if @variant == "invalid", do: "Select an available profile."}
        disabled={@variant in ~w(disabled multiple_disabled remote_disabled)} required />
      <p class="muted small">Selected value: {cond do @multiple -> Enum.join(@values["output_channels"], ", "); @remote -> @values["selected_worker"]; true -> @values["model"] end}</p>
    </form>
    """
  end

  def example(%{name: "dialog"} = assigns) do
    ~H"""
    <.dialog id={@example_id} disabled={@variant == "disabled"}>
      <:trigger>Configure profile</:trigger>
      <:title>Execution profile</:title>
      <p>Choose the profile for this preview.</p>
      <.select_field id={@example_id <> "-profile"} name="profile" label="Profile"
        value="balanced" options={[{"Balanced", "balanced"}, {"Fast feedback", "fast"}]} />
      <:footer><.shared_button variant="outline" phx-click={close_dialog(@example_id)}>Close</.shared_button></:footer>
    </.dialog>
    """
  end

  def example(%{name: "dropdown_menu"} = assigns) do
    ~H"""
    <.dropdown_menu id={@example_id} disabled={@variant == "disabled"}>
      <:trigger>Component actions</:trigger>
      <.dropdown_menu_item phx-click={Phoenix.LiveView.JS.navigate("/gallery/button")}>Inspect button</.dropdown_menu_item>
      <.dropdown_menu_item phx-click={Phoenix.LiveView.JS.navigate("/gallery/card")}>Inspect card</.dropdown_menu_item>
      <.dropdown_menu_item disabled>Publish unavailable</.dropdown_menu_item>
    </.dropdown_menu>
    """
  end

  def example(%{name: "popover"} = assigns) do
    ~H"""
    <.popover id={@example_id} label="Profile information" placement={if @variant == "top", do: "top-start", else: "bottom-start"} disabled={@variant == "disabled"}>
      <:trigger>Profile details</:trigger>
      <p>Balanced profiles prioritize routine feedback and verification.</p>
      <button type="button" class="interactive-trigger" popovertarget={@example_id} popovertargetaction="hide">Close</button>
    </.popover>
    """
  end

  def example(%{name: "tooltip"} = assigns) do
    ~H"""
    <.tooltip id={@example_id} label="Changes require review before publication." placement={if @variant == "bottom", do: "bottom", else: "top"} disabled={@variant == "disabled"}>
      <:trigger>Review policy</:trigger>
    </.tooltip>
    """
  end

  def example(%{name: "tabs"} = assigns) do
    ~H"""
    <.tabs id={@example_id} label="Profile details" selected={@values["tab"]}
      on_change={if @interactive, do: "primitive_tab"}>
      <:tab id="overview" label="Overview"><p>Balanced profile with an operator review step.</p></:tab>
      <:tab id="activity" label="Activity"><p>Verification report prepared for review.</p></:tab>
      <:tab id="advanced" label="Advanced" disabled><p>Advanced configuration is unavailable.</p></:tab>
    </.tabs>
    """
  end

  def example(%{name: "accordion"} = assigns) do
    ~H"""
    <.accordion id={@example_id} multiple={@variant == "multiple"}>
      <:item :if={@variant != "empty"} title="What does this profile include?" open={@variant in ["expanded", "multiple"]}>
        <p>Task planning, implementation, and verification summaries.</p>
      </:item>
      <:item :if={@variant != "empty"} title="Who reviews changes?" open={@variant == "multiple"}>
        <p>The operator reviews proposed changes before publication.</p>
      </:item>
    </.accordion>
    """
  end
end
