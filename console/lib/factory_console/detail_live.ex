defmodule FactoryConsole.DetailLive do
  @moduledoc """
  Read-only detail for one run from the same sources as `InboxLive`.

  Local observations are last-known file state, not a fresh Linear or
  GitHub check. Missing, malformed, or unsafe records render as an
  unavailable state instead of a fabricated success.
  """

  use Phoenix.LiveView, layout: false

  alias FactoryConsole.{Fixtures, RunDetail, RunRoots}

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
      case Enum.find(runs, &(&1.id == id)) do
        nil -> nil
        run -> RunDetail.project(run, now, max_age)
      end

    {:ok,
     socket
     |> assign(:detail, detail)
     |> assign(:errors, errors)
     |> assign(:source, if(roots == [], do: "synthetic fixtures", else: "local run roots"))}
  end

  @impl true
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <main>
      <p><a href="/">All runs</a></p>
      <p :if={@detail == nil}>Run not found or unavailable. It may be unreadable, unsafe, or outside the configured run roots.</p>
      <section :if={@detail != nil}>
        <h1><%= @detail.issue %></h1>
        <p>Status: <%= @detail.status %></p>
        <p>Run: <%= @detail.id %></p>
        <p>Attempt: <%= if @detail.attempt, do: @detail.attempt, else: "unknown" %></p>
        <p>Source: <%= @detail.source %> (<%= @source %>)</p>
        <p>Observed at: <%= format_time(@detail.observed_at) %></p>
        <p :if={@detail.issue_url}><a href={@detail.issue_url} rel="noopener" target="_blank">Linear issue</a></p>
        <p :if={@detail.summary}>Summary: <%= @detail.summary %></p>
        <p :if={@detail.proposal}>Proposal: <%= @detail.proposal %></p>
        <p :if={@detail.commit}>Commit: <%= @detail.commit %></p>
        <p>Tests: <%= @detail.evidence.tests %> · CI: <%= @detail.evidence.ci %> · PR: <%= if @detail.evidence.pull_request, do: @detail.evidence.pull_request, else: "unknown" %></p>
        <p :if={@detail.blocker}>Problem: <%= @detail.blocker.problem %></p>
        <p :if={@detail.blocker && @detail.blocker.remedy}>Remedy: <%= @detail.blocker.remedy %></p>
        <p>Local file observation only. Not a fresh Linear or GitHub check.</p>
      </section>
      <section :if={@errors != []} aria-label="Unreadable records">
        <h2>Unreadable records</h2>
        <ul>
          <li :for={error <- @errors}><%= error.path %>: <%= error.reason %></li>
        </ul>
      </section>
    </main>
    """
  end

  defp format_time(nil), do: "unknown"
  defp format_time(%DateTime{} = time), do: DateTime.to_iso8601(time)
end
