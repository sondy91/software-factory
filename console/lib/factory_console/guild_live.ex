defmodule FactoryConsole.GuildLive do
  @moduledoc """
  Read-only Agent Guild view: one quest traced to trusted evidence for one
  persistent logical worker. Renders projections only; it writes nothing and
  never grants, approves, or merges anything.
  """

  use Phoenix.LiveView, layout: false

  alias FactoryConsole.{Guild, GuildFixtures}

  @impl true
  def mount(_params, _session, socket) do
    verified =
      Guild.project(GuildFixtures.verified_outcome(), GuildFixtures.verified_observations())

    real = Guild.project(GuildFixtures.real_outcome(), GuildFixtures.real_observations())

    {:ok,
     socket
     |> assign(:verified, verified)
     |> assign(:real, real)
     |> assign(:worker, GuildFixtures.worker())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main>
      <p><a href="/">All runs</a></p>
      <h1>Agent Guild</h1>
      <p>Read-only. Human review, approval, and merge policies still govern execution.</p>
      <section aria-label="Worker">
        <h2><%= @worker.display_name %></h2>
        <p>Worker: <%= @worker.id %></p>
        <ul>
          <li :for={session <- @worker.history}>
            <%= session.provider %> session <%= session.session_id %> at <%= DateTime.to_iso8601(session.occurred_at) %>
          </li>
        </ul>
        <p>Provider and session changes preserve this worker identity and history.</p>
      </section>
      <section aria-label="Verified quest">
        <h2>Quest <%= @verified.issue %> (synthetic verified fixture)</h2>
        <p>Outcome: <%= @verified.outcome_id %></p>
        <p>Worker: <%= @verified.worker_id %></p>
        <p>State: <%= @verified.state %></p>
        <p>Accepted: <%= @verified.accepted %> · Duplicates: <%= @verified.duplicates %> · Rejected: <%= @verified.rejected %></p>
        <ul>
          <li :for={entry <- @verified.provenance}>
            <%= entry.kind %> from <%= entry.source %> by <%= entry.verifier %> at <%= DateTime.to_iso8601(entry.occurred_at) %> (<%= entry.occurrence_key %>)
          </li>
        </ul>
      </section>
      <section aria-label="Real quest trace">
        <h2>Quest <%= @real.issue %> (real check and merge facts)</h2>
        <p>Outcome: <%= @real.outcome_id %></p>
        <p>State: <%= @real.state %></p>
        <p :if={@real.missing != []}>Missing trusted evidence: <%= Enum.join(@real.missing, ", ") %></p>
        <p>Human acceptance is unknown for this historical trace, so it is not shown as completed.</p>
      </section>
    </main>
    """
  end
end
