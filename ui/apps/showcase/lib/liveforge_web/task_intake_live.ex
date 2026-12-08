defmodule LiveforgeWeb.TaskIntakeLive do
  @moduledoc "Preview-only task creation for a single sample repository."
  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.DirectoryComponents
  import LiveforgeWeb.TaskIntakeComponents
  alias Liveforge.{Directory, TaskIntake, TaskIntakeStore}

  @impl true
  def mount(params, _, socket) do
    view = if params["view"] == "board", do: %{"view" => "board"}, else: %{}
    {:ok, assign(socket, values: TaskIntake.defaults(), errors: %{}, checked: false, view: view)}
  end

  @impl true
  def handle_event("intake_validate", %{"task" => params}, socket) when is_map(params) do
    {values, errors} = TaskIntake.validate(params)

    {:noreply,
     assign(socket, values: values, errors: if(socket.assigns.checked, do: errors, else: %{}))}
  end

  def handle_event("intake_create", %{"task" => params}, socket) when is_map(params) do
    case TaskIntakeStore.add(params, Directory.fixture_issue_refs()) do
      {:ok, task} ->
        path = Directory.path(:tasks, Map.put(socket.assigns.view, "selected", task.id))

        {:noreply,
         socket |> put_flash(:info, "Task added to the preview queue.") |> push_navigate(to: path)}

      {:error, errors} ->
        {values, _} = TaskIntake.validate(params)
        {:noreply, assign(socket, values: values, errors: errors, checked: true)}
    end
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <.factory_shell current={:tasks} title="New task" subtitle="Describe the work and how you’ll know it is done.">
      <p class="directory-preview-note muted small">Tasks stay in the preview queue until the app restarts. Queuing a task does not start a worker.</p>
      <.task_intake_form id="task-intake" values={@values} errors={@errors} interactive={true}
        back_path={Directory.path(:tasks, @view)} />
    </.factory_shell>
    """
  end
end
