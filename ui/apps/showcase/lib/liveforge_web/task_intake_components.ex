defmodule LiveforgeWeb.TaskIntakeComponents do
  @moduledoc "A task intake form with caller-owned validation and submission."
  use Phoenix.Component
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  import LiveforgeUI.InputComponents
  alias Liveforge.{Directory, TaskIntake}

  attr(:id, :string, required: true)
  attr(:values, :map, required: true)
  attr(:errors, :map, default: %{})
  attr(:interactive, :boolean, default: false)
  attr(:back_path, :string, default: "/factory/tasks")

  def task_intake_form(assigns) do
    ~H"""
    <form id={@id} class="task-intake-form" phx-change={if @interactive, do: "intake_validate"}
          phx-submit={if @interactive, do: "intake_create"}>
      <fieldset disabled={!@interactive}>
        <legend class="sr-only">Task details</legend>
        <dl class="task-intake-repo"><dt>Repository</dt><dd>{TaskIntake.repository()}</dd></dl>
        <.intake_field :for={{name, label, limit, type} <- [
          {"title", "Title", 120, "text"}, {"description", "Description", 600, "textarea"},
          {"criteria", "Acceptance criteria", 1200, "textarea"}
        ]} id={@id <> "-" <> name} name={name} label={label} type={type} limit={limit}
           value={@values[name]} error={@errors[name]} />
        <div class="task-intake-options">
          <.intake_select id={@id <> "-source"} name="source" label="Source" value={@values["source"]} error={@errors["source"]} choices={TaskIntake.sources()} />
          <.intake_select id={@id <> "-priority"} name="priority" label="Priority" value={@values["priority"]} error={@errors["priority"]} choices={TaskIntake.priorities()} />
        </div>
        <.intake_field :if={@values["source"] == "Linear"} id={@id <> "-source-ref"} name="source_ref"
          label="Linear issue key" type="text" limit={20} value={@values["source_ref"]} error={@errors["source_ref"]} />
        <p :if={@values["source"] == "Linear"} class="muted small">Copy the issue title, description, and criteria from Linear. The preview records the issue key.</p>
        <p :if={@errors["form"]} class="task-intake-error" role="alert">{@errors["form"]}</p>
        <div class="task-intake-actions">
          <a class="directory-action" href={@back_path}>Cancel</a>
          <.shared_button type="submit" disabled={!@interactive}>Queue task</.shared_button>
        </div>
      </fieldset>
    </form>
    """
  end

  defp intake_field(assigns) do
    ~H"""
    <.input_field :if={@type == "text"} id={@id} name={"task[#{@name}]"} label={@label}
      value={@value} required maxlength={@limit} error={@error} />
    <.textarea_field :if={@type == "textarea"} id={@id} name={"task[#{@name}]"} label={@label}
      value={@value} required maxlength={@limit} rows="3" error={@error} />
    """
  end

  defp intake_select(assigns) do
    ~H"""
    <.select_field id={@id} name={"task[#{@name}]"} label={@label} value={@value}
      options={Enum.map(@choices, &{Directory.label(&1), &1})} error={@error} />
    """
  end
end
