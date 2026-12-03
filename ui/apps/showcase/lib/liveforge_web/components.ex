defmodule LiveforgeWeb.Components do
  @moduledoc "Liveforge AI components. Domain state belongs to the caller; components render escaped data."
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias PetalComponents.Chat
  import LiveforgeUI.DisplayComponents, only: [badge: 1, avatar: 1, progress: 1]

  attr(:status, :string,
    values: ~w(running queued complete failed awaiting approved denied pending cancelled unknown),
    default: "running"
  )

  def status(assigns) do
    ~H"""
    <.badge class={"badge badge-#{@status}"} dot tone={case @status do "failed" -> "danger"; "denied" -> "danger"; "awaiting" -> "warning"; _ -> "neutral" end}>{@status}</.badge>
    """
  end

  attr(:id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:issue, :string, required: true)
  attr(:worker, :string, required: true)
  attr(:status, :string, default: "running")
  attr(:progress, :integer, default: 0)
  slot(:actions)

  def agent_card(assigns) do
    ~H"""
    <article id={@id} class="card agent-card" data-state={@status}>
      <div class="row"><span class="mono muted">{@issue}</span><.status status={@status}/></div>
      <h3>{@title}</h3>
      <p class="muted">software-factory <span aria-hidden="true">/</span> feat/token-refresh</p>
      <div class="row worker"><.avatar id={@id <> "-worker-avatar"} name={@worker} decorative /><span>{@worker}<small class="muted">Isolated Docker worker</small></span><span class="mono push">4m 32s</span></div>
      <.progress value={@progress} label={"#{@title} progress"}/>
      <div class="row muted small"><span>{@progress}% complete</span><span>12.4k tokens</span></div>
      <div :if={@actions != []} class="actions">{render_slot(@actions)}</div>
    </article>
    """
  end

  attr(:id, :string, required: true)
  attr(:steps, :list, required: true)
  attr(:current, :integer, required: true)

  def plan(assigns) do
    ~H"""
    <section id={@id} class="card"><div class="section-head"><h3>Execution plan</h3><span class="mono muted small">{min(@current, length(@steps))}/{length(@steps)}</span></div>
      <ol class="plan"><li :for={{step, i} <- Enum.with_index(@steps)} class={if i < @current, do: "done", else: ""} aria-current={if i == @current, do: "step", else: nil}><span class="step">{if i < @current, do: "✓", else: i + 1}</span><div><strong>{step.title}</strong><p class="muted small">{step.detail}</p></div></li></ol>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:status, :string, default: "complete")
  attr(:name, :string, required: true)
  attr(:command, :string, required: true)
  slot(:inner_block, required: true)

  def tool_panel(assigns) do
    ~H"""
    <details id={@id} class="card tool" open><summary><span class="tool-icon">⌘</span><strong>{@name}</strong><.status status={@status}/></summary><div class="tool-body"><span class="eyebrow">INPUT</span><pre><code>{@command}</code></pre><span class="eyebrow">RESULT</span><div class="tool-result">{render_slot(@inner_block)}</div></div></details>
    """
  end

  attr(:id, :string, required: true)
  attr(:decision, :string, required: true)

  def approval(assigns) do
    ~H"""
    <section class="card approval"><div class="row"><span class="amber">◇ Human checkpoint</span><.status status={@decision}/></div><h3>Publish the draft pull request?</h3><p class="muted">Allow worker Wraith-01 to publish the reviewed branch to GitHub. This demo performs no external action.</p><button id={"#{@id}-trigger"} disabled={@decision != "pending"} phx-click={JS.dispatch("forge:open", to: "##{@id}")}>Review request <span aria-hidden="true">↗</span></button></section>
    <dialog id={@id} phx-hook="Approval" phx-update="ignore" aria-labelledby={"#{@id}-title"} aria-describedby={"#{@id}-description"}>
      <span class="eyebrow amber">APPROVAL REQUIRED</span><h2 id={"#{@id}-title"}>Publish draft pull request</h2><p id={"#{@id}-description"}>Wraith-01 requests permission to publish SF-142 to software-factory. Scope: create one draft PR. No merge permission.</p><pre>github.create_pull_request<br/>branch: feat/token-refresh<br/>base: main · draft: true</pre><div class="actions"><button class="secondary" data-close autofocus>Cancel</button><button class="danger" data-decision="deny">Deny</button><button data-decision="approve">Approve once</button></div>
    </dialog>
    """
  end

  attr(:id, :string, required: true)
  slot(:inner_block, required: true)

  def log_viewer(assigns) do
    ~H"""
    <section class="card terminal"><div class="section-head"><h3><span class="green">●</span> Worker output</h3><span class="mono muted small">plain text · bounded stream</span></div><div id={@id} class="log-output" phx-hook="LogTail" tabindex="0" role="region" aria-label="Worker logs"><div id={"#{@id}-lines"} phx-update="stream">{render_slot(@inner_block)}</div></div><div class="terminal-footer muted small">UTF-8 <span>Read-only log · no shell access</span></div></section>
    """
  end

  attr(:id, :string, required: true)
  attr(:messages, :list, required: true)

  def chat_thread(assigns) do
    ~H"""
    <section id={@id} class="card petal-scope"><div class="section-head"><h3>Run conversation</h3><span class="muted small">Operator ↔ agent</span></div>
      <Chat.conversation id={"#{@id}-messages"} aria-label="Run conversation">
        <LiveforgeUI.UtilityPrimitives.message :for={msg <- @messages} role={if msg.role == "Austin", do: "user", else: "assistant"}>
          <:avatar><span class="avatar" aria-hidden="true">{if msg.role == "Austin", do: "AS", else: "◇"}</span></:avatar>
          <strong class="small">{msg.role}</strong><p>{msg.text}</p>
        </LiveforgeUI.UtilityPrimitives.message>
        <:footer><Chat.prompt_input id={"#{@id}-composer"} name="message" aria_label="Message to agent" placeholder="Add context to this run…" phx-submit="message">
          <:actions><input type="hidden" name="_composer" value={"#{@id}-composer"}/></:actions>
        </Chat.prompt_input></:footer>
      </Chat.conversation>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:running, :boolean, default: false)

  def activity_orb(assigns) do
    ~H"""
    <div id={@id} class="activity-orb" data-running={to_string(@running)}><div class="orbit" aria-hidden="true"><span>✧</span></div><div><span class="eyebrow">ORCHESTRATOR</span><h3>{if @running, do: "Turning intent into progress", else: "Ready for the next mission"}</h3><p class="muted small">4 workers available · policy-controlled execution</p></div></div>
    """
  end
end
