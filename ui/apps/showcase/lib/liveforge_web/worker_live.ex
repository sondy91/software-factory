defmodule LiveforgeWeb.WorkerLive do
  @moduledoc "Configure shared, in-memory worker examples in the factory preview."
  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.DirectoryComponents, only: [factory_shell: 1]
  import LiveforgeUI.InputComponents
  import LiveforgeUI.BrandComponents, only: [shared_button: 1]
  alias Liveforge.WorkerStore

  def mount(params, _, socket) do
    id = if is_binary(params["worker"]), do: String.slice(params["worker"], 0, 64)
    worker = if is_binary(id), do: WorkerStore.get(id)
    values = values(worker)

    {:ok,
     assign(socket,
       id: id,
       worker: worker,
       values: values,
       saved: values,
       errors: %{},
       notice: nil
     )}
  end

  def handle_event("change", %{"worker" => params}, socket) when is_map(params) do
    values = WorkerStore.normalize(params)
    {:noreply, assign(socket, values: values, errors: WorkerStore.validate(values), notice: nil)}
  end

  def handle_event("save", %{"worker" => params}, socket) when is_map(params) do
    values = WorkerStore.normalize(params)

    case WorkerStore.save(socket.assigns.id, values) do
      {:ok, worker} ->
        {:noreply,
         socket
         |> put_flash(:info, "Worker saved in the shared demo preview.")
         |> push_navigate(to: Liveforge.Directory.path(:agents, %{"selected" => worker.id}))}

      {:error, errors} when is_map(errors) ->
        {:noreply, assign(socket, values: values, errors: errors, notice: nil)}

      {:error, :not_found} ->
        {:noreply, assign(socket, worker: nil, notice: "This worker is no longer available.")}
    end
  end

  def handle_event("discard", _, socket),
    do:
      {:noreply,
       assign(socket, values: socket.assigns.saved, errors: %{}, notice: "Changes discarded.")}

  def handle_event(_, _, socket), do: {:noreply, socket}

  defp values(nil),
    do: %{"name" => "", "role" => "builder", "model" => "gpt-6.1-terra", "capacity" => "1"}

  defp values(worker),
    do: %{
      "name" => worker.name,
      "role" => worker.role_key,
      "model" => worker.model,
      "capacity" => to_string(worker.capacity)
    }

  def render(assigns) do
    ~H"""
    <.factory_shell current={:agents} title={if @id, do: "Manage worker", else: "Add worker"} subtitle="Configure a worker for your factory preview.">
      {render_content(assigns)}
    </.factory_shell>
    """
  end

  def render_content(assigns) do
    assigns =
      assigns
      |> assign(:roles, WorkerStore.roles())
      |> assign(:models, WorkerStore.models())
      |> assign_new(:interactive, fn -> true end)

    ~H"""
      <div class="worker-page">
        <a class="worker-back" href="/factory/agents">← Back to agents</a>
        <p class="worker-note">Demo preview: changes are shared in memory until the app restarts. No agents are run and no credentials are stored.</p>
        <%= if @id && !@worker do %>
          <section class="worker-card"><h2>Worker not found</h2><p>That worker is not available in this preview.</p><a href="/factory/agents">Return to agents</a></section>
        <% else %>
          <section :if={@worker} class="worker-card worker-status" aria-label="Worker status">
            <div><span class="worker-eyebrow">WORKER ID</span><strong>{@worker.id}</strong></div>
            <div><span class="worker-eyebrow">STATUS</span><strong class={if @worker.connection_status == "online", do: "worker-online", else: "worker-offline"}>{String.capitalize(@worker.connection_status)}</strong></div>
            <div><span class="worker-eyebrow">LAST CHECK-IN</span><strong>{@worker.last_check_in || "No check-in yet"}</strong></div>
          </section>
          <form id="worker-form" phx-change={if @interactive, do: "change"} phx-submit={if @interactive, do: "save"} class="worker-card worker-form" novalidate>
            <fieldset class="worker-form-fields" disabled={!@interactive}>
            <div><h2>Worker details</h2><p>Set the role, model, and capacity for this example worker.</p></div>
            <div class="worker-fields">
              <.input_field id="worker-name" name="worker[name]" label="Worker name" required
                value={@values["name"]} maxlength="100" error={@errors["name"]} />
              <.select_field id="worker-role" name="worker[role]" label="Role" value={@values["role"]}
                options={Enum.map(@roles, &{String.capitalize(&1), &1})} error={@errors["role"]} />
              <.select_field id="worker-model" name="worker[model]" label="Model" value={@values["model"]}
                options={Enum.map(@models, &{&1, &1})} error={@errors["model"]} />
              <.input_field id="worker-capacity" name="worker[capacity]" label="Capacity" type="number"
                min="1" max="8" step="1" value={@values["capacity"]} help="Concurrent runs, 1–8" error={@errors["capacity"]} />
            </div>
            <p :if={@errors["form"]} class="worker-error" role="alert">{@errors["form"]}</p>
            <div class="worker-actions"><p role="status">{@notice || if(@values != @saved, do: "Unsaved changes", else: "No unsaved changes")}</p>
              <.shared_button variant="outline" phx-click="discard" disabled={@values == @saved}>Discard</.shared_button>
              <.shared_button type="submit" disabled={@errors != %{} or (@id != nil and @values == @saved)}>{if @id, do: "Save changes", else: "Add worker"}</.shared_button>
            </div>
            </fieldset>
          </form>
        <% end %>
      </div>
    """
  end
end
