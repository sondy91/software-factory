defmodule ConsumerSmoke.SampleLive do
  use Phoenix.LiveView, layout: false
  use LiveforgeUI
  def mount(_, _, socket), do: {:ok, assign(socket, count: 0)}
  def handle_event("increment", _, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <main class="liveforge-ui" data-theme="dark" data-accent="neutral" style="padding:2rem;max-width:48rem;margin:auto;min-height:100vh">
      <.brand_logo id="consumer-brand" name="Independent consumer"/>
      <.card id="consumer-card" title="Components from a dependency" description="This application has no showcase dependency or copied component source.">
        <.input_field id="consumer-name" name="name" label="Workspace name" value="Example workspace"/>
        <.number_input id="consumer-workers" name="workers" label="Workers" value={4} min={1} max={8}/>
        <.theme_picker id="consumer-theme" show_label/>
        <.shared_button phx-click="increment">Increment</.shared_button><output id="consumer-count" aria-live="polite">{@count}</output>
        <.copy_button id="consumer-copy" text="Reusable package"/>
        <:footer><.badge>Dependency loaded</.badge><.keycap>Ctrl K</.keycap></:footer>
      </.card>
    </main>
    """
  end
end
