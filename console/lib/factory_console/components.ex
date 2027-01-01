defmodule FactoryConsole.Components do
  @moduledoc "Shared read-only presentation for the inbox and run detail."
  use Phoenix.Component

  alias FactoryConsole.Presentation

  attr(:status, :atom, required: true)

  def status_badge(assigns) do
    ~H"""
    <span class={"badge badge-#{@status}"} data-status={@status}><%= Presentation.status_label(@status) %></span>
    """
  end

  attr(:detail, :map, required: true)
  attr(:now, :any, required: true)
  attr(:source, :string, required: true)

  def detail_panel(assigns) do
    ~H"""
    <article class="detail" data-run-detail={@detail.id}>
      <h2><%= @detail.issue %></h2>
      <dl>
        <dt>Run</dt>
        <dd><%= @detail.id %></dd>
        <dt>Attempt</dt>
        <dd><%= if @detail.attempt, do: @detail.attempt, else: "unknown" %></dd>
        <dt>Status</dt>
        <dd><.status_badge status={@detail.status} /></dd>
        <dt>Last known stage</dt>
        <dd><%= Presentation.stage_label(@detail.stage) %></dd>
        <dt>Freshness</dt>
        <dd><%= Presentation.freshness_label(@detail.freshness) %> - <%= Presentation.observed_text(@detail.observed_at, @now) %></dd>
        <dt>Source</dt>
        <dd><%= @detail.source %> (<%= @source %>)</dd>
        <dt>Observed at</dt>
        <dd><%= if @detail.observed_at, do: DateTime.to_iso8601(@detail.observed_at), else: "unknown" %></dd>
        <dt :if={@detail.commit}>Commit</dt>
        <dd :if={@detail.commit}><%= @detail.commit %></dd>
      </dl>
      <p :if={@detail.summary}><strong>Summary:</strong> <%= @detail.summary %></p>
      <p :if={@detail.proposal}><strong>Proposal:</strong> <%= @detail.proposal %></p>
      <div :if={@detail.blocker} class="notice">
        <p><strong>Worker problem:</strong> <%= @detail.blocker.problem %></p>
        <p :if={@detail.blocker.remedy}><strong>Proposed remedy (not an approval):</strong> <%= @detail.blocker.remedy %></p>
      </div>
      <section class="evidence" aria-label="Evidence from this observation">
        <h3>Evidence from this observation only</h3>
        <p>Tests: <%= Presentation.evidence_label(@detail.evidence.tests) %> - CI: <%= Presentation.evidence_label(@detail.evidence.ci) %> - PR: <%= if @detail.evidence.pull_request, do: "##{@detail.evidence.pull_request}", else: "unknown" %></p>
        <p :if={@detail.issue_url}><a href={@detail.issue_url} rel="noopener" target="_blank">Linear issue</a></p>
        <p :if={@detail.pr_url}><a href={@detail.pr_url} rel="noopener" target="_blank">Pull request</a></p>
        <p>Local observation only. Not a fresh Linear or GitHub check. Stale evidence is not presented as live fact.</p>
      </section>
      <section class="decisions" aria-label="Decision controls">
        <fieldset disabled>
          <legend>Decision controls</legend>
          <p>Non-operational in this read-only phase. These controls do not submit or change anything.</p>
          <button type="button" disabled>Approve</button>
          <button type="button" disabled>Deny</button>
          <button type="button" disabled>Request changes</button>
        </fieldset>
      </section>
    </article>
    """
  end

  attr(:errors, :list, required: true)

  def error_banner(assigns) do
    ~H"""
    <section :if={@errors != []} class="alert" role="alert" aria-label="Unreadable records">
      <h2>Unreadable records</h2>
      <p>These records were not guessed at. Refresh re-reads local sources only.</p>
      <ul>
        <li :for={error <- @errors}><%= error.path %>: <%= error.reason %></li>
      </ul>
    </section>
    """
  end
end
