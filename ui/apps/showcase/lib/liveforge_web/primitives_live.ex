defmodule LiveforgeWeb.PrimitivesLive do
  @moduledoc "An interactive playground for reusable foundations."
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.PrimitiveExamples
  alias Liveforge.PrimitivesDemo

  def mount(_, _, socket), do: {:ok, load(socket)}

  def load(socket) do
    assign(socket,
      primitive_values: PrimitivesDemo.defaults(),
      primitive_errors: %{},
      primitive_notice: nil
    )
  end

  def handle_event(event, params, socket), do: event(socket, event, params)

  def event(socket, event, %{"primitives" => params})
      when event in ~w(primitive_change primitive_save) and is_map(params) do
    values = PrimitivesDemo.normalize(Map.merge(socket.assigns.primitive_values, params))
    errors = if event == "primitive_save", do: PrimitivesDemo.errors(values), else: %{}

    notice =
      if event == "primitive_save" and errors == %{}, do: "Preview values accepted.", else: nil

    {:noreply,
     assign(socket, primitive_values: values, primitive_errors: errors, primitive_notice: notice)}
  end

  def event(socket, "primitive_tab", %{"value" => value}) when value in ~w(overview activity) do
    {:noreply,
     assign(socket, :primitive_values, Map.put(socket.assigns.primitive_values, "tab", value))}
  end

  def event(socket, "primitive_page", %{"page" => page})
      when is_binary(page) and byte_size(page) <= 5 do
    case Integer.parse(page) do
      {number, ""} when number in 1..10000 ->
        {:noreply,
         assign(
           socket,
           :primitive_values,
           Map.put(socket.assigns.primitive_values, "page", Integer.to_string(number))
         )}

      _ ->
        {:noreply, socket}
    end
  end

  def event(socket, "primitive_confirm", %{"decision" => decision})
      when decision in ~w(confirm cancel) do
    {:noreply,
     assign(
       socket,
       :primitive_notice,
       if(decision == "confirm",
         do: "Preview setting confirmed.",
         else: "Preview setting cancelled."
       )
     )}
  end

  def event(socket, "primitive_action", %{"action" => action})
      when action in ~w(inspect compare) do
    {:noreply,
     assign(
       socket,
       :primitive_notice,
       if(action == "inspect", do: "Inspect preview selected.", else: "Compare preview selected.")
     )}
  end

  def event(socket, "primitive_group_submit", %{"primitives" => params}) when is_map(params) do
    values = PrimitivesDemo.normalize(Map.merge(socket.assigns.primitive_values, params))

    {:noreply,
     assign(socket,
       primitive_values: values,
       primitive_notice: "Branch preview inspected: " <> values["branch"]
     )}
  end

  def event(socket, "primitive_search_workers", term),
    do: {:reply, Liveforge.ChoiceDemo.search(term), socket}

  def event(socket, _, _), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <div id="workspace" class="workspace liveforge-ui" phx-hook="Workspace" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <header class="topbar">
        <nav class="row" aria-label="Library"><a href="/gallery">All components</a><a href="/storybook">Storybook</a></nav>
        <div class="controls"><span id="connection" role="status" aria-live="polite"></span><.theme_picker id="primitive-theme" /><button type="button" data-theme-toggle aria-label="Toggle light or dark theme">Theme</button></div>
      </header>
      <main id="main" class="primitives-page">
        <header class="primitives-heading"><h1>UI foundations</h1><a href="/foundations/lab">Open interaction lab →</a><p class="muted">Shared controls used by the component library.</p></header>
        <div class="primitives-grid">
          <section class="primitives-section" :for={{name, title} <- examples()} aria-labelledby={"foundation-" <> name}>
            <h2 id={"foundation-" <> name}>{title}</h2>
            <div class="primitives-example"><.specimen name={name} values={@primitive_values} errors={@primitive_errors} notice={@primitive_notice} interactive={true} /></div>
          </section>
        </div>
        <section class="primitives-choice-extensions" aria-labelledby="choice-extensions">
          <h2 id="choice-extensions">Choice capabilities</h2><p class="muted small">Extensions of the shared combobox primitive.</p>
          <div class="primitives-grid">
            <section class="primitives-section" aria-labelledby="multiple-choice-title"><h3 id="multiple-choice-title">Multiple selections</h3><.specimen name="combobox" variant="multiple" values={@primitive_values} interactive={true}/></section>
            <section class="primitives-section" aria-labelledby="remote-choice-title"><h3 id="remote-choice-title">Asynchronous search</h3><.specimen name="combobox" variant="remote" values={@primitive_values} interactive={true}/></section>
          </div>
        </section>
      </main>
    </div>
    """
  end
end
