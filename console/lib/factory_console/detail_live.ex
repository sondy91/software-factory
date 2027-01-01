defmodule FactoryConsole.DetailLive do
  @moduledoc """
  Read-only detail for one run from the same sources as `InboxLive`.

  Local observations are last-known file state, not a fresh Linear or
  GitHub check. Missing, malformed, or unsafe records render as an
  unavailable state instead of a fabricated success.
  """

  use Phoenix.LiveView, layout: false

  alias FactoryConsole.{Components, Fixtures, RunDetail, RunRoots}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    roots = RunRoots.configured_roots()
    now = DateTime.utc_now()
    max_age = Application.get_env(:factory_console, :max_age_seconds, 3600)

    {runs, errors} =
      case roots do
        [] -> {Fixtures.snapshots(now), []}
        _ -> RunRoots.load(roots)
      end

    detail =
      Enum.find(runs, &(&1.id == id))
      |> then(fn
        nil -> nil
        run -> RunDetail.project(run, now, max_age)
      end)

    {:ok,
     socket
     |> assign(:detail, detail)
     |> assign(:errors, errors)
     |> assign(:now, now)
     |> assign(:source, if(roots == [], do: "synthetic fixtures", else: "local run roots"))}
  end

  @impl true
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <main class="layout">
      <div>
        <a class="back" href="/">Back to inbox</a>
        <div :if={@detail == nil} class="alert" role="alert">
          <h1>Run not found or unavailable</h1>
          <p>It may be unreadable, unsafe, or outside the configured run roots.</p>
        </div>
        <Components.detail_panel :if={@detail != nil} detail={@detail} now={@now} source={@source} />
        <Components.error_banner errors={@errors} />
      </div>
    </main>
    <link rel="stylesheet" href="/css/console.css" />
    <script src="/js/console.js" defer></script>
    """
  end
end
