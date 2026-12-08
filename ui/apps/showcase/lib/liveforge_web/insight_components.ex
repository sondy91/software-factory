defmodule LiveforgeWeb.InsightComponents do
  @moduledoc "Presentation-only, bounded agent and context insights."
  use Phoenix.Component
  import LiveforgeWeb.Components, only: [status: 1]
  import PetalComponents.Progress, only: [progress: 1]
  alias Liveforge.FactoryInsights

  attr(:id, :string, required: true)
  attr(:parent, :map, default: nil)
  attr(:agents, :list, default: [])

  def subagent_activity(assigns) do
    assigns =
      assign(assigns,
        parent: if(assigns.parent, do: FactoryInsights.agent(assigns.parent)),
        agents: FactoryInsights.agents(assigns.agents)
      )

    ~H"""
    <section id={@id} class="card petal-scope insight-card subagent-activity" aria-label="Subagent activity">
      <div class="insight-heading"><div><span class="insight-kicker">EXECUTION</span><h3>Subagent activity</h3></div><span class="insight-count">{length(@agents)} delegated</span></div>
      <p class="insight-subtitle">Parent session and delegated work</p>
      <p :if={!@parent && @agents == []} class="insight-empty">No agent activity reported yet.</p>
      <div :if={@parent} class="insight-parent"><span class="insight-group-label">PARENT SESSION</span><.agent_row agent={@parent}/></div>
      <div :if={@agents != []} class="insight-children"><span class="insight-group-label">DELEGATED AGENTS</span><ul><li :for={agent <- @agents}><.agent_row agent={agent}/></li></ul></div>
    </section>
    """
  end

  attr(:agent, :map, required: true)

  defp agent_row(assigns) do
    ~H"""
    <div class="insight-agent"><span class="insight-avatar" aria-hidden="true">{String.first(@agent.name) || "?"}</span><div class="insight-agent-main"><div class="insight-agent-title"><div><a :if={@agent.session_id} href={"/sessions/" <> @agent.session_id}>{@agent.name}</a><strong :if={!@agent.session_id}>{@agent.name}</strong><span class="insight-role">{@agent.role}</span></div><.status status={@agent.status}/></div><p>{@agent.activity}</p><div class="insight-progress" :if={@agent.progress != nil}><.progress value={@agent.progress} max={100} label={"#{@agent.name} progress"} size="xs"/><span>{@agent.progress}%</span></div><span :if={@agent.progress == nil} class="insight-unknown">Progress unknown</span></div></div>
    """
  end

  attr(:id, :string, required: true)
  attr(:metrics, :map, default: nil)

  def context_metrics(assigns) do
    metrics = FactoryInsights.metrics(assigns.metrics)

    assigns =
      assign(assigns,
        metrics: metrics,
        percentage: percentage(metrics),
        over_capacity: over_capacity?(metrics)
      )

    ~H"""
    <section id={@id} class="card petal-scope insight-card context-metrics" aria-label="Context metrics">
      <div class="insight-heading"><div><span class="insight-kicker">TOKEN USAGE</span><h3>Context window</h3></div><span :if={@percentage != nil} class={if @over_capacity, do: "insight-limit", else: "insight-count"}>{@percentage}% used</span></div>
      <p :if={!@metrics} class="insight-empty">No context metrics reported yet.</p>
      <div :if={@metrics}>
        <p class="insight-capacity"><strong>{number(@metrics.used)}</strong> <span>of {number(@metrics.capacity)} tokens</span></p>
        <.progress :if={@percentage != nil} value={min(@percentage, 100)} max={100} label="Context window used" size="sm"/>
        <p :if={@percentage == nil} class="insight-unknown">Context usage or capacity unknown.</p>
        <p :if={@over_capacity} class="insight-limit">Reported usage exceeds capacity.</p>
        <dl class="insight-stats"><div><dt>Input</dt><dd>{number(@metrics.input)}</dd></div><div><dt>Output</dt><dd>{number(@metrics.output)}</dd></div><div><dt>Cached</dt><dd>{number(@metrics.cached)}</dd></div></dl>
        <div class="insight-cost"><div><span class="insight-group-label">REPORTED COST</span><strong>{money(@metrics.cost, @metrics.currency)}</strong></div><div><span class="insight-group-label">BUDGET</span><strong>{money(@metrics.budget, @metrics.currency)}</strong></div></div>
        <p :if={@metrics.cost != nil && @metrics.budget != nil && @metrics.cost > @metrics.budget} class="insight-limit">Reported cost exceeds budget.</p>
        <p class="insight-disclaimer">Caller-reported values; no pricing is calculated.</p>
      </div>
    </section>
    """
  end

  defp percentage(%{used: used, capacity: capacity})
       when is_integer(used) and is_integer(capacity),
       do: round(used * 100 / capacity)

  defp percentage(_), do: nil

  defp over_capacity?(%{used: used, capacity: capacity})
       when is_integer(used) and is_integer(capacity),
       do: used > capacity

  defp over_capacity?(_), do: false
  defp number(nil), do: "Unknown"

  defp number(n),
    do:
      n
      |> Integer.to_string()
      |> String.reverse()
      |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
      |> String.reverse()

  defp money(nil, _), do: "Unknown"
  defp money(_, nil), do: "Unknown currency"
  defp money(n, currency), do: currency <> " " <> :erlang.float_to_binary(n / 1, decimals: 2)
end
