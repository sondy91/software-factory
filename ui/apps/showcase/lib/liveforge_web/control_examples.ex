defmodule LiveforgeWeb.ControlExamples do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeUI.ControlPrimitives
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  alias Phoenix.LiveView.JS

  attr(:name, :string, required: true)
  attr(:variant, :string, required: true)
  attr(:values, :map, required: true)
  attr(:interactive, :boolean, default: false)
  attr(:example_id, :string, required: true)
  attr(:notice, :string, default: nil)

  def example(%{name: "alert_dialog"} = assigns) do
    ~H"""
    <div>
      <.alert_dialog id={@example_id} title={if @variant == "destructive", do: "Discard this draft?", else: "Use this execution profile?"}
        description="This confirms a local preview setting. No agent or external action runs."
        variant={if @variant == "destructive", do: "destructive", else: "default"} trigger_disabled={@variant == "disabled"}
        confirm_label={if @variant == "destructive", do: "Discard preview", else: "Use profile"}
        on_confirm={if @interactive, do: JS.push("primitive_confirm", value: %{decision: "confirm"}), else: %JS{}}
        on_cancel={if @interactive, do: JS.push("primitive_confirm", value: %{decision: "cancel"}), else: %JS{}}>
        <:trigger>Review preview setting</:trigger>
        <p class="muted small">Profile: balanced · review required</p>
      </.alert_dialog>
      <p :if={@notice} class="muted small" role="status">{@notice}</p>
    </div>
    """
  end

  def example(%{name: "button_group"} = assigns) do
    ~H"""
    <.button_group id={@example_id} label="Preview actions" orientation={if @variant == "vertical", do: "vertical", else: "horizontal"}>
      <.shared_button variant="outline" disabled={@variant == "disabled"} phx-click={if @interactive, do: JS.push("primitive_action", value: %{action: "inspect"})}>Inspect</.shared_button>
      <.shared_button variant="outline" disabled={@variant == "disabled"} phx-click={if @interactive, do: JS.push("primitive_action", value: %{action: "compare"})}>Compare</.shared_button>
      <.shared_button variant="outline" disabled>Publish</.shared_button>
    </.button_group>
    <p :if={@notice} class="muted small" role="status">{@notice}</p>
    """
  end

  def example(%{name: "input_group"} = assigns) do
    ~H"""
    <form class="primitive-demo" id={@example_id <> "-form"} phx-change={if @interactive, do: "primitive_change"} phx-submit={if @interactive, do: "primitive_group_submit"}>
      <.input_group id={@example_id} name="primitives[branch]" label="Branch name" value={@values["branch"]}
        prefix="refs/heads/" suffix={if @variant == "suffix", do: "branch"} help="The prefix is part of the preview display."
        error={if @variant == "invalid", do: "Choose a valid branch name."} disabled={@variant == "disabled"} readonly={@variant == "readonly"} maxlength="80">
        <:actions><.shared_button type="submit" variant="ghost" size="sm">Inspect</.shared_button></:actions>
      </.input_group>
      <p class="muted small">Current value: <span data-primitive-current>{@values["branch"]}</span></p>
      <p :if={@notice} class="muted small" role="status">{@notice}</p>
    </form>
    """
  end

  def example(%{name: "slider"} = assigns) do
    ~H"""
    <form class="primitive-demo" id={@example_id <> "-form"} phx-change={if @interactive, do: "primitive_change"}>
      <.slider id={@example_id} name="primitives[parallelism]" label="Concurrent tasks" value={String.to_integer(@values["parallelism"])} min={1} max={8}
        help="Limit the number of workers allowed to run together." error={if @variant == "invalid", do: "Review the worker limit."} disabled={@variant == "disabled"}/>
      <p class="muted small">Current value: <span data-primitive-current>{@values["parallelism"]}</span></p>
    </form>
    """
  end
end
