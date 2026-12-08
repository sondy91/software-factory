defmodule LiveforgeWeb.ConsoleLive do
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.Components
  alias PetalComponents.Button

  def mount(_, _, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Liveforge.PubSub, "demo:run")
    run = Liveforge.Simulator.snapshot()

    {:ok,
     socket
     |> assign(
       run: run,
       variant: "running",
       messages: [
         %{
           role: "Austin",
           text: "Fix token refresh expiry handling. Keep the change scoped and open a draft PR."
         },
         %{
           role: "Wraith-01",
           text:
             "I found the expiry boundary. I’ll update the handler, add regression coverage, and request approval before publishing."
         }
       ]
     )
     |> stream(:logs, run.logs)}
  end

  def handle_info({:run, run}, socket) do
    old = socket.assigns.run
    reset = run.tick < old.tick or (run.tick == 0 and run.logs != old.logs)
    logs = if reset, do: run.logs, else: Enum.filter(run.logs, &(&1.id > old.tick))
    socket = socket |> assign(:run, run) |> stream(:logs, logs, reset: reset, limit: -100)
    {:noreply, socket}
  end

  def handle_event("toggle", _, socket), do: act(socket, :toggle)
  def handle_event("reset", _, socket), do: act(socket, :reset)
  def handle_event("approve", _, socket), do: act(socket, :approve)
  def handle_event("deny", _, socket), do: act(socket, :deny)

  def handle_event("variant", %{"variant" => v}, socket)
      when v in ~w(running queued complete failed awaiting),
      do: {:noreply, assign(socket, :variant, v)}

  def handle_event("message", %{"message" => text} = params, socket) when is_binary(text) do
    text = text |> String.trim() |> String.slice(0, 500)

    messages =
      if text == "",
        do: socket.assigns.messages,
        else: Enum.take(socket.assigns.messages ++ [%{role: "Austin", text: text}], -20)

    socket = assign(socket, :messages, messages)
    composer = params["_composer"]

    socket =
      if text != "" and is_binary(composer) and
           Regex.match?(~r/\A[A-Za-z0-9_-]{1,100}\z/, composer),
         do: push_event(socket, "pc-chat-set-input", %{id: composer, value: ""}),
         else: socket

    {:noreply, socket}
  end

  defp act(socket, action) do
    run = Liveforge.Simulator.act(action)
    handle_info({:run, run}, socket)
  end

  def render(assigns) do
    assigns =
      assign(assigns, :steps, [
        %{
          title: "Inspect repository",
          detail: "Read issue, policies, and authentication modules"
        },
        %{title: "Implement scoped change", detail: "Update expiry checks and refresh fallback"},
        %{title: "Verify behavior", detail: "Run tests and inspect the generated diff"},
        %{title: "Request human review", detail: "Publish a draft PR after approval"}
      ])

    ~H"""
    <div id="workspace" phx-hook="Workspace" class="workspace liveforge-ui" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <aside class="sidebar"><a class="brand" href="/" aria-label="Liveforge home"><span class="brand-mark">✧</span>liveforge<span class="version">LAB</span></a><div class="workspace-label eyebrow">PERSONAL WORKSPACE</div><div class="workspace-name"><span class="avatar">AS</span>Austin’s factory<span class="push muted">⌄</span></div><div class="eyebrow nav-label">BUILD</div><nav aria-label="Primary"><a href="/factory"><span>◈</span> Factory workspace</a><.link navigate="/" class={if @live_action == :console, do: "active", else: ""}><span>▦</span> Operations <span class="nav-count">4</span></.link><.link navigate="/gallery" class={if @live_action == :gallery, do: "active", else: ""}><span>◇</span> Component lab</.link></nav><div class="sidebar-note"><span class="green">●</span> Local simulation<p>Real LiveView events.<br/>No connected agents.</p></div><footer class="small muted">Liveforge UI · Prototype 01<br/>Phoenix native / HTML first</footer></aside>
      <div class="content"><header class="topbar"><span class="muted small">Workspace <span class="crumb">/</span> <strong>{if @live_action == :gallery, do: "Component lab", else: "Operations"}</strong></span><div class="controls"><.theme_picker id="accent" label="Accent"/><button class="secondary compact" data-theme-toggle aria-label="Toggle light and dark theme">◐ Theme</button><span id="connection" role="status" class="connection small">● Live</span></div></header>
      <main id="main"><div class="page-heading"><div><span class="eyebrow">{if @live_action == :gallery, do: "DESIGN SYSTEM / 7 COMPONENTS", else: "SOFTWARE FACTORY / OVERVIEW"}</span><h1>{if @live_action == :gallery, do: "Component lab", else: "Mission control"}<span class="heading-dot">.</span></h1><p class="muted">{if @live_action == :gallery, do: "Inspect the building blocks. Same tokens, real interactions, native LiveView.", else: "From issue to reviewed pull request. Every step, in view."}</p></div><div class="actions petal-scope"><Button.button variant="outline" phx-click="reset">↺ Reset</Button.button><Button.button phx-click="toggle">{if @run.running, do: "Ⅱ Pause simulation", else: "▶ Run simulation"}</Button.button></div></div>
      <div :if={@live_action == :gallery} class="lab-toolbar card"><label for="variant">Task state</label><form phx-change="variant"><select id="variant" name="variant"><option :for={v <- ~w(running queued complete failed awaiting)} value={v} selected={v == @variant}>{v}</option></select></form><span class="muted small">Use Theme and Accent above to inspect all components.</span></div>
      <div class="metrics"><div><span class="muted small">Worker capacity</span><strong>04<span class="muted"> / 04</span></strong><small class="green">All systems ready</small></div><div><span class="muted small">Run progress</span><strong>{@run.tick}<span class="muted"> / 12</span></strong><small class="muted">Simulated execution events</small></div><div><span class="muted small">Approval gate</span><strong class="metric-word">{String.capitalize(@run.decision)}</strong><small class="amber">Human controls publishing</small></div><div><span class="muted small">Context budget</span><strong>12.4<span class="muted">k</span></strong><small class="muted">9.7% of 128k tokens</small></div></div>
      <.activity_orb id="activity" running={@run.running}/>
      <div class="section-title"><h2>{if @live_action == :gallery, do: "Component specimens", else: "Active mission"}</h2><span class="mono small muted">SF-142 / feat/token-refresh</span></div>
      <div class="console-grid"><div class="stack"><.agent_card id="task" title="Fix token refresh expiry handling" issue="SF-142" worker="Wraith-01" status={if @live_action == :gallery, do: @variant, else: if(@run.tick == 12, do: "complete", else: "running")} progress={round(@run.tick / 12 * 100)}/><.plan id="plan" steps={@steps} current={div(@run.tick, 3)}/><.approval id="publish-approval" decision={@run.decision}/></div>
      <div class="stack"><.tool_panel id="tool" name="Repository verification" command="mix test test/auth/token_refresh_test.exs"><p><span class="green">✓</span> 12 tests passed <span class="muted">· 0 failures · 0.42s</span></p><p class="muted small">Regression: expired tokens request a fresh session.</p></.tool_panel><.log_viewer id="worker-log"><div :for={{dom_id, log} <- @streams.logs} id={dom_id} class="log-line"><span class="log-index">{String.pad_leading(to_string(log.id), 2, "0")}</span><span>{log.text}</span></div></.log_viewer><.chat_thread id="chat" messages={@messages}/></div></div>
      <footer class="main-footer muted small">Liveforge / component exploration <span>Shared simulation · state survives reconnects</span></footer>
      </main></div>
    </div>
    """
  end
end
