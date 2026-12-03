defmodule LiveforgeWeb.DeliverySpecimens do
  @moduledoc false
  use Phoenix.Component
  import LiveforgeWeb.InboxComponents
  import LiveforgeWeb.PullRequestComponents
  import LiveforgeWeb.TaskIntakeComponents
  alias Liveforge.{Inbox, PullRequests, TaskIntake, WorkerStore}
  alias LiveforgeWeb.WorkerLive

  @names ~w(task_intake_form pull_request_browser pull_request_detail operator_inbox pull_requests_screen inbox_screen worker_management)
  def names, do: @names

  attr(:name, :string, required: true)
  attr(:variant, :string, default: "default")

  def specimen(assigns) do
    assigns = assign(assigns, :sample_id, "delivery-#{assigns.name}-#{assigns.variant}")

    ~H"""
    <.show name={@name} variant={@variant} sample_id={@sample_id} />
    """
  end

  defp show(%{name: "task_intake_form"} = assigns) do
    assigns = assign(assigns, :values, sample_task(assigns.variant))

    ~H"""
    <a class="directory-action" href="/factory/tasks/new">Open task intake</a>
    <.task_intake_form id={@sample_id} values={@values} />
    """
  end

  defp show(%{name: name} = assigns) when name in ~w(pull_request_browser pull_requests_screen) do
    state =
      if assigns.variant == "empty",
        do: PullRequests.state(%{"q" => "no matches"}),
        else: PullRequests.state(%{"selected" => "428"})

    assigns = assign(assigns, :state, state)

    ~H"""
    <a class="directory-action" href="/factory/pull-requests?selected=428">Open pull request review</a>
    <.pull_request_browser id={@sample_id} state={@state} patch={false} />
    """
  end

  defp show(%{name: "pull_request_detail"} = assigns) do
    state = PullRequests.state(%{"selected" => "428"})
    assigns = assign(assigns, :state, state)

    ~H"""
    <.pull_request_detail id={@sample_id} pull_request={@state.selected} file={@state.file} selectable={false} />
    """
  end

  defp show(%{name: name} = assigns) when name in ~w(operator_inbox inbox_screen) do
    entries = if assigns.variant == "empty", do: [], else: Inbox.entries()
    assigns = assign(assigns, :entries, entries)

    ~H"""
    <a class="directory-action" href="/factory/inbox">Open operator inbox</a>
    <.operator_inbox id={@sample_id} entries={@entries} patch={false} />
    """
  end

  defp show(%{name: "worker_management"} = assigns) do
    worker = WorkerStore.get("worker-5")

    values = %{
      "name" => worker.name,
      "role" => worker.role_key,
      "model" => worker.model,
      "capacity" => to_string(worker.capacity)
    }

    assigns =
      assign(assigns,
        worker_preview: %{
          __changed__: %{},
          id: worker.id,
          worker: worker,
          values: values,
          saved: values,
          errors: %{},
          notice: nil,
          interactive: false
        }
      )

    ~H"""
    <a class="directory-action" href="/factory/agents/manage?worker=worker-5">Open worker configuration</a>
    {WorkerLive.render_content(@worker_preview)}
    """
  end

  defp sample_task("linear") do
    Map.merge(TaskIntake.defaults(), %{
      "title" => "Document worker lease expiry",
      "description" => "Explain how the controller handles a missed worker check-in.",
      "criteria" => "Document the stale threshold and the recovery procedure.",
      "source" => "Linear",
      "source_ref" => "SF-151"
    })
  end

  defp sample_task(_), do: TaskIntake.defaults()
end
