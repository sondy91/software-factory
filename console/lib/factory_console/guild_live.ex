defmodule FactoryConsole.GuildLive do
  @moduledoc """
  Read-only Agent Guild view: one quest traced to trusted evidence for one
  persistent logical worker. Renders projections only; it writes nothing and
  never grants, approves, or merges anything.

  When run roots are configured, the first quest-bearing run found (by
  sorted run directory) is shown from `QuestRead` — real controller state
  re-projected through `Guild`. With no roots configured, deterministic
  fixtures are used instead, labelled as such.
  """

  use Phoenix.LiveView, layout: false

  alias FactoryConsole.{Guild, GuildFixtures, QuestRead, RunRoots}

  @impl true
  def mount(_params, _session, socket) do
    verified =
      Guild.project(GuildFixtures.verified_outcome(), GuildFixtures.verified_observations())

    real = Guild.project(GuildFixtures.real_outcome(), GuildFixtures.real_observations())

    {real_runs, errors} =
      case RunRoots.configured_roots() do
        [] -> {[], []}
        roots -> QuestRead.load_roots(roots)
      end

    {:ok,
     socket
     |> assign(:verified, verified)
     |> assign(:real, real)
     |> assign(:worker, GuildFixtures.worker())
     |> assign(:real_run, List.first(Enum.reverse(real_runs)))
     |> assign(:real_run_errors, errors)
     |> assign(:source, if(real_runs == [], do: "fixtures", else: "local run roots"))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main class="layout">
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
      <section aria-label="Real quest" :if={@real_run != nil}>
        <h2>Quest <%= @real_run.issue %> (real run <%= @real_run.run_id %>)</h2>
        <p>Run status: <%= @real_run.status %> · Worker: <%= @real_run.worker_id %></p>
        <p>Quest state: <%= @real_run.quest.state %></p>
        <ul>
          <li :for={assignment <- @real_run.assignments}>
            Attempt <%= assignment.attempt %>: <%= assignment.harness %> <%= assignment.model %> (<%= assignment.provider %>) — <%= assignment.status %>
          </li>
        </ul>
        <p :if={@real_run.quest.missing != []}>Missing trusted evidence: <%= Enum.join(@real_run.quest.missing, ", ") %></p>
        <ul>
          <li :for={entry <- @real_run.quest.provenance}>
            <%= entry.kind %> from <%= entry.source %> by <%= entry.verifier %> at <%= DateTime.to_iso8601(entry.occurred_at) %> (<%= entry.occurrence_key %>)
          </li>
        </ul>
      </section>
      <section aria-label="Real quest trace" :if={@real_run == nil}>
        <h2>Quest <%= @real.issue %> (real check and merge facts)</h2>
        <p>Outcome: <%= @real.outcome_id %></p>
        <p>State: <%= @real.state %></p>
        <p :if={@real.missing != []}>Missing trusted evidence: <%= Enum.join(@real.missing, ", ") %></p>
        <p>Human acceptance is unknown for this historical trace, so it is not shown as completed.</p>
      </section>
    </main>
    <link rel="stylesheet" href="/css/console.css" />
    <script src="/js/console.js" defer></script>
    """
  end
end
