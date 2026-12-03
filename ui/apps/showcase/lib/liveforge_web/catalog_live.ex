defmodule LiveforgeWeb.CatalogLive do
  use Phoenix.LiveView, layout: false
  import LiveforgeUI.BrandComponents
  import LiveforgeWeb.LoginComponents
  import LiveforgeUI.ThemeComponents
  import LiveforgeWeb.RichResponseComponents
  import LiveforgeWeb.MessageActionComponents
  import LiveforgeWeb.ObservationComponents
  import LiveforgeWeb.OverlayComponents
  import LiveforgeWeb.WorkspaceComponents
  import LiveforgeWeb.OperationComponents
  import LiveforgeWeb.ClarificationComponents
  import LiveforgeWeb.ResponseComponents
  import LiveforgeWeb.DiagnosticComponents
  import LiveforgeWeb.EvidenceComponents
  import LiveforgeWeb.TurnComponents
  import LiveforgeWeb.PromptComponents
  import LiveforgeWeb.DeliveryComponents
  import LiveforgeWeb.ArtifactComponents
  import LiveforgeWeb.VerificationComponents
  import LiveforgeWeb.ControlComponents
  import LiveforgeWeb.FoundationComponents
  import LiveforgeWeb.Components
  import LiveforgeWeb.SessionComponents
  import LiveforgeWeb.ExplorerComponents
  import LiveforgeWeb.ReviewComponents
  import LiveforgeWeb.InsightComponents
  import LiveforgeWeb.NavigationComponents
  import LiveforgeWeb.MonitoringComponents
  alias Liveforge.Catalog

  def mount(_, _, socket) do
    {:ok,
     socket
     |> assign(
       primitive_values: Liveforge.PrimitivesDemo.defaults(),
       primitive_errors: %{},
       primitive_notice: nil,
       workspace_group_id: nil,
       workspace_context_token: nil,
       operations_table: Liveforge.Operations.table_fixture("default"),
       navigation_values: Liveforge.Navigation.defaults(),
       navigation_saved: Liveforge.Navigation.defaults(),
       navigation_errors: %{},
       navigation_notice: "Changes are a local preview.",
       navigation_readonly: false,
       notification_entries: Liveforge.Monitoring.notifications(),
       notification_filter: "all",
       control_state: Liveforge.SessionControlState.fixture("running"),
       control_feedback: "",
       factory_attention: false,
       factory_agents: Liveforge.FactoryInsights.attributes("subagent_activity", "default"),
       factory_context: Liveforge.FactoryInsights.attributes("context_metrics", "default"),
       factory_monitoring: Liveforge.Monitoring.metrics(),
       foundation_model: "auto",
       foundation_notice: "Choose an execution profile or inspect the configuration.",
       params: %{},
       selected: nil,
       review_file: Liveforge.Review.file("sf-142", "token"),
       output_query: "",
       output_channel: "all",
       selected_event: Liveforge.SessionFixtures.event("evt-003"),
       variant: "",
       decision: "pending",
       messages: fixture_messages(),
       log_seq: 2,
       counts: Catalog.counts(),
       groups: Catalog.groups(),
       entries: Catalog.entries()
     )
     |> LiveforgeWeb.LoginLive.load()
     |> LiveforgeWeb.ObservationLive.load("sf-142")
     |> LiveforgeWeb.ResponseIntegration.mount()
     |> assign(Liveforge.Workbench.defaults())
     |> assign(Liveforge.Workflow.defaults())
     |> stream(:specimen_logs, fixture_logs())}
  end

  def handle_params(params, _, socket) do
    selected = Catalog.find(params["id"])
    variants = if selected, do: selected["variants"], else: []

    variant =
      if params["variant"] in variants, do: params["variant"], else: List.first(variants) || ""

    filters = Map.take(params, ~w(q group stage kind))
    token = LiveforgeWeb.WorkbenchLive.context_token()

    {:noreply,
     socket
     |> assign(
       primitive_values:
         LiveforgeWeb.PrimitiveExamples.values_for(selected && selected["name"], variant)
         |> then(fn values ->
           if selected && selected["name"] == "pagination" && params["page"],
             do:
               Map.put(
                 values,
                 "page",
                 Integer.to_string(Liveforge.PrimitivesDemo.page_number(params["page"]))
               ),
             else: values
         end),
       primitive_errors: %{},
       primitive_notice: nil,
       workspace_group_id:
         case selected && selected["name"] do
           "resizable_workspace" -> "specimen-split-group"
           "ai_workbench" -> "workbench-split-group"
           _ -> nil
         end,
       workspace_context_token: token,
       navigation_values:
         LiveforgeWeb.NavigationComponents.attributes("advanced_forms", variant).values,
       navigation_saved: Liveforge.Navigation.defaults(),
       navigation_errors:
         LiveforgeWeb.NavigationComponents.attributes("advanced_forms", variant).errors,
       navigation_notice: "Changes are a local preview.",
       navigation_readonly: variant == "readonly",
       notification_entries: Liveforge.Monitoring.fixture("notifications", variant).entries,
       notification_filter: Liveforge.Monitoring.fixture("notifications", variant).filter,
       control_state:
         if(variant == "empty", do: nil, else: Liveforge.SessionControlState.fixture(variant)),
       control_feedback: "",
       factory_attention: false,
       factory_agents: Liveforge.FactoryInsights.attributes("subagent_activity", "default"),
       factory_context: Liveforge.FactoryInsights.attributes("context_metrics", "default"),
       factory_monitoring: Liveforge.Monitoring.metrics(),
       params: filters,
       selected: selected,
       review_file: Liveforge.Review.file("sf-142", "token"),
       output_query: "",
       output_channel: if(variant in ~w(stdout stderr), do: variant, else: "all"),
       selected_event: inspector_event(variant),
       variant: variant,
       entries: Catalog.filter(filters),
       unknown: Map.has_key?(params, "id") and is_nil(selected),
       decision: if(variant in ~w(approved denied), do: variant, else: "pending"),
       messages: if(variant == "empty", do: [], else: fixture_messages()),
       log_seq: 2
     )
     |> assign(
       :operations_table,
       Liveforge.Operations.table_fixture(
         if(selected && selected["name"] == "data_table", do: variant, else: "default")
       )
     )
     |> assign(Liveforge.Workbench.gallery(if(selected, do: selected["name"]), variant))
     |> then(fn socket ->
       assign(
         socket,
         :workbench_overlays,
         Map.put(socket.assigns.workbench_overlays, :context_token, token)
       )
     end)
     |> assign(Liveforge.Workflow.gallery(if(selected, do: selected["name"]), variant))
     |> LiveforgeWeb.LoginLive.load(
       if(selected && selected["name"] == "login_form", do: variant, else: "default")
     )
     |> LiveforgeWeb.ObservationLive.load("sf-142")
     |> LiveforgeWeb.ObservationLive.message_fixture(
       if(selected && selected["name"] == "message_actions", do: variant, else: "default")
     )
     |> LiveforgeWeb.ResponseIntegration.attach(
       selected && selected["name"] in ~w(ai_workbench streaming_response) && variant == "default"
     )
     |> stream(:specimen_logs, if(variant == "empty", do: [], else: fixture_logs()), reset: true)}
  end

  def handle_event(event, params, socket)
      when event in ~w(primitive_change primitive_save primitive_tab primitive_page primitive_confirm primitive_action primitive_group_submit primitive_search_workers),
      do: LiveforgeWeb.PrimitivesLive.event(socket, event, params)

  def handle_event(event, params, socket)
      when event in ~w(navigation_go navigation_validate navigation_save navigation_reset),
      do: LiveforgeWeb.NavigationComponents.handle_demo_event(event, params, socket)

  def handle_event("factory_advance", params, socket) do
    if socket.assigns.selected && socket.assigns.selected["name"] == "factory_workspace",
      do: LiveforgeWeb.FactoryLive.handle_event("factory_advance", params, socket),
      else: {:noreply, socket}
  end

  def handle_event(event, params, socket)
      when event in ~w(delivery_filter delivery_select history_select artifact_select),
      do: LiveforgeWeb.FactoryLive.workflow_event(socket, event, params)

  def handle_event(event, params, socket)
      when event in ~w(diagnostic_filter diagnostic_frame evidence_select turn_checkpoint turn_suggestion prompt_change prompt_submit prompt_action questionnaire_event workspace_resize workspace_reset),
      do: LiveforgeWeb.WorkbenchLive.demo_event(socket, event, params)

  def handle_event(event, params, socket)
      when event in ~w(observe_action observe_select observe_filter observe_clear observe_resize observe_reset_layout observe_message_action observe_followup_change observe_followup_submit observe_followup_reference observe_followup_decide) do
    if socket.assigns.selected &&
         socket.assigns.selected["name"] in ~w(session_observation session_conversation message_actions) &&
         message_specimen_event?(socket, event, params),
       do: LiveforgeWeb.ObservationLive.event(socket, event, params),
       else: {:noreply, socket}
  end

  def handle_event("login_preview", params, socket) do
    if socket.assigns.selected && socket.assigns.selected["name"] in ~w(login_form login_screen),
      do: LiveforgeWeb.LoginLive.event(socket, "login_preview", params),
      else: {:noreply, socket}
  end

  def handle_event("overlay_event", params, socket) do
    if socket.assigns.selected &&
         socket.assigns.selected["name"] in ~w(overlay_primitives ai_workbench),
       do: LiveforgeWeb.WorkbenchLive.demo_event(socket, "overlay_event", params),
       else: {:noreply, socket}
  end

  def handle_event("operations-table", params, socket),
    do: LiveforgeWeb.FactoryLive.table_event(socket, params)

  def handle_event("response_action", params, socket) do
    if socket.assigns.selected &&
         socket.assigns.selected["name"] in ~w(ai_workbench streaming_response),
       do: LiveforgeWeb.ResponseIntegration.action(socket, params),
       else: {:noreply, socket}
  end

  def handle_event("notification_action", params, socket),
    do: LiveforgeWeb.FactoryLive.notification_event(socket, params)

  def handle_event("session_control", params, socket) do
    if socket.assigns.selected &&
         socket.assigns.selected["name"] in ~w(intervention_controls session_workspace),
       do: local_event(socket, params),
       else: {:noreply, socket}
  end

  def handle_event(event, params, socket)
      when event in ~w(foundation_model foundation_check foundation_confirm foundation_cancel),
      do: LiveforgeWeb.FoundationComponents.handle_demo_event(event, params, socket)

  def handle_event("filter", params, socket),
    do: {:noreply, push_patch(socket, to: catalog_url(Map.take(params, ~w(q group stage kind))))}

  def handle_event("variant", %{"variant" => v}, socket) do
    if socket.assigns.selected && v in socket.assigns.selected["variants"] do
      {:noreply,
       push_patch(socket,
         to:
           catalog_url(
             Map.merge(socket.assigns.params, %{
               "id" => socket.assigns.selected["name"],
               "variant" => v
             })
           )
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("select_file", %{"file-id" => id}, socket) do
    case Liveforge.Review.file("sf-142", id) do
      nil -> {:noreply, socket}
      file -> {:noreply, assign(socket, :review_file, file)}
    end
  end

  def handle_event("select_event", %{"event-id" => id}, socket) do
    case Liveforge.SessionFixtures.event(id) do
      nil -> {:noreply, socket}
      event -> {:noreply, assign(socket, :selected_event, event)}
    end
  end

  def handle_event("filter_output", params, socket) do
    query = if is_binary(params["query"]), do: String.slice(params["query"], 0, 200), else: ""
    channel = if params["channel"] in ~w(stdout stderr), do: params["channel"], else: "all"
    {:noreply, assign(socket, output_query: query, output_channel: channel)}
  end

  def handle_event("approve", _, socket), do: decide(socket, "approved")
  def handle_event("deny", _, socket), do: decide(socket, "denied")

  def handle_event("reset_specimen", _, socket),
    do:
      {:noreply,
       push_patch(socket,
         to:
           catalog_url(
             Map.merge(socket.assigns.params, %{"id" => "approval", "variant" => "pending"})
           )
       )}

  def handle_event("append_log", _, socket) do
    n = socket.assigns.log_seq + 1

    {:noreply,
     socket
     |> assign(:log_seq, n)
     |> stream_insert(
       :specimen_logs,
       %{id: n, text: "stdout · specimen event #{n}: verification completed"},
       limit: -100
     )}
  end

  def handle_event("message", params, socket),
    do: LiveforgeWeb.ConsoleLive.handle_event("message", params, socket)

  def handle_info({:observe_tick, _, _} = message, socket),
    do: LiveforgeWeb.ObservationLive.info(socket, message)

  def handle_info({:login_preview_complete, _, _} = message, socket),
    do: LiveforgeWeb.LoginLive.info(socket, message)

  def handle_info({:response_updated, _, _}, socket),
    do: {:noreply, LiveforgeWeb.ResponseIntegration.refresh(socket)}

  def handle_info(_, socket), do: {:noreply, socket}

  defp message_specimen_event?(socket, event, params) do
    if socket.assigns.selected["name"] == "message_actions" do
      is_map(params) and socket.assigns.variant not in ~w(empty unavailable) and
        event in ~w(observe_message_action observe_followup_change observe_followup_submit observe_followup_reference observe_followup_decide) and
        (event not in ~w(observe_message_action observe_followup_decide) or
           params["event_id"] ==
             Liveforge.MessageActions.fixture(socket.assigns.variant).message.id)
    else
      true
    end
  end

  defp inspector_event("empty"), do: nil
  defp inspector_event("message"), do: Liveforge.SessionFixtures.event("evt-001")
  defp inspector_event("approval"), do: Liveforge.SessionFixtures.event("evt-005")
  defp inspector_event(_), do: Liveforge.SessionFixtures.event("evt-003")

  defp decide(socket, decision),
    do:
      {:noreply,
       assign(
         socket,
         :decision,
         if(socket.assigns.decision == "pending", do: decision, else: socket.assigns.decision)
       )}

  def catalog_url(params) do
    id = params["id"]

    query =
      params
      |> Map.delete("id")
      |> Enum.reject(fn {_, v} -> v in [nil, ""] end)
      |> Map.new()
      |> URI.encode_query()

    "/gallery" <>
      if(id, do: "/" <> URI.encode_www_form(id), else: "") <>
      if(query == "", do: "", else: "?" <> query)
  end

  defp fixture_messages,
    do: [
      %{
        role: "Austin",
        text: "Keep the token refresh fix scoped and request review before publishing."
      },
      %{
        role: "Wraith-01",
        text: "The expiry boundary is identified. I’m preparing regression coverage."
      }
    ]

  defp fixture_logs,
    do: [
      %{id: 1, text: "stdout · worker ready in isolated workspace"},
      %{id: 2, text: "stderr · sample warning: optional cache unavailable"}
    ]

  defp steps,
    do: [
      %{title: "Inspect repository", detail: "Read issue and authentication boundaries"},
      %{
        title: "Implement scoped change",
        detail: "Update expiry checks and add regression coverage"
      },
      %{title: "Verify and request review", detail: "Run tests and prepare a draft PR"}
    ]

  def render(assigns) do
    assigns = assign(assigns, :steps, steps())

    ~H"""
    <div id="workspace" phx-hook="Workspace" class="workspace catalog-workspace" data-theme="dark" data-accent="neutral">
      <a class="skip" href="#main">Skip to content</a>
      <aside class="sidebar">
        <.link navigate="/" class="brand"><span class="brand-mark">✧</span>liveforge<span class="version">LAB</span></.link>
        <div class="eyebrow nav-label">COMPONENT SYSTEM</div>
        <nav aria-label="Primary"><.link navigate="/">▦ Operations</.link><.link patch="/gallery" class="active">◇ Component catalog</.link><.link href="/storybook">▧ Storybook</.link><.link href="/sessions">◎ Sessions</.link></nav>
        <div class="eyebrow nav-label">COLLECTIONS</div>
        <nav class="collection-nav" aria-label="Collections">
          <.link patch={catalog_url(%{})} aria-current={if @params["group"] in [nil, ""], do: "page", else: nil}>All collections <span class="nav-count">{@counts.total}</span></.link>
          <.link :for={group <- @groups} patch={catalog_url(Map.merge(@params, %{"group" => group}))} aria-current={if @params["group"] == group, do: "page", else: nil}>{group}<span class="nav-count">{Enum.count(Catalog.entries(), &(&1["group"] == group))}</span></.link>
        </nav>
        <div class="sidebar-note"><span class="green">●</span> Living inventory<p>Source and examples available.<br/>Readiness is tracked separately.</p></div>
        <footer class="muted small">Prototype ≠ production ready<br/>Browser QA pending</footer>
      </aside>
      <div class="content">
        <header class="topbar"><span class="muted small"><a href="/foundations">UI foundations</a> <span class="crumb">/</span> Component catalog</span><div class="controls"><.theme_picker id="accent" label="Accent"/><button class="secondary compact" data-theme-toggle aria-label="Toggle light and dark theme">◐ Theme</button><span id="connection" class="connection small" role="status">● Live</span></div></header>
        <main id="main">
          <div class="page-heading"><div><span class="eyebrow">BUILDING BLOCKS / PATTERNS / SCREENS</span><h1>Component catalog<span class="heading-dot">.</span></h1><p class="muted">Explore what exists. Inspect its states. See what we still need to build.</p></div><.link navigate="/" class="catalog-action">Open operations example ↗</.link></div>
          <div class="metrics catalog-metrics"><div><span class="muted small">Inventory</span><strong>{@counts.total}</strong><small class="muted">Components and compositions</small></div><div><span class="muted small">Prototypes with examples</span><strong>{@counts.prototypes}</strong><small class="green">Source exists · QA pending</small></div><div><span class="muted small">Planned</span><strong>{@counts.planned}</strong><small class="muted">Visible gaps in the library</small></div><div><span class="muted small">Production ready</span><strong>{@counts.ready}</strong><small class="amber">No readiness claims yet</small></div></div>
          <form id="catalog-filters" phx-change="filter" phx-submit="filter" class="card catalog-filters">
            <div><label for="catalog-search">Search catalog</label><input id="catalog-search" name="q" type="search" value={@params["q"] || ""} placeholder="Search components or patterns…" phx-debounce="250" maxlength="120" /></div>
            <div><label for="catalog-group">Collection</label><select id="catalog-group" name="group"><option value="">All collections</option><option :for={group <- @groups} value={group} selected={@params["group"] == group}>{group}</option></select></div>
            <div><label for="catalog-kind">Type</label><select id="catalog-kind" name="kind"><option value="">All types</option><option value="component" selected={@params["kind"] == "component"}>Components</option><option value="composition" selected={@params["kind"] == "composition"}>Compositions</option></select></div>
            <div><label for="catalog-stage">Build stage</label><select id="catalog-stage" name="stage"><option value="">All stages</option><option value="prototype" selected={@params["stage"] == "prototype"}>Prototype</option><option value="planned" selected={@params["stage"] == "planned"}>Planned</option><option value="ready" selected={@params["stage"] == "ready"}>Production ready</option></select></div>
            <button type="submit" class="secondary">Apply</button><.link patch="/gallery" class="small muted">Clear</.link>
          </form>
          <section :if={@unknown} class="card catalog-empty" role="status"><h2>Catalog entry not found</h2><p class="muted">Choose an entry below. Unknown names never load code or create atoms.</p></section>
          <section :if={@selected} id="catalog-detail" class="catalog-detail" aria-label="Selected catalog entry">
            <div class="section-title"><div><span class="eyebrow">{@selected["group"]} / {@selected["kind"]}</span><h2>{@selected["title"]}</h2></div><.link patch={catalog_url(@params)} class="small muted">Close details ×</.link></div>
            <div class="catalog-detail-grid">
              <div class="card specimen"><div class="section-head"><h3>{if @selected["preview"], do: "Interactive specimen", else: "Planned capability"}</h3><span class={"build-stage stage-#{@selected["stage"]}"}>{@selected["stage"]}</span></div>
                <div class="specimen-body" id={"preview-#{@selected["name"]}"}>
                  <p class="muted">{@selected["description"]}</p>
                  <form :if={@selected["variants"] != []} phx-change="variant" class="variant-control"><label for="specimen-variant">Variation</label><select id="specimen-variant" name="variant"><option :for={v <- @selected["variants"]} value={v} selected={v == @variant}>{v}</option></select></form>
                  <.agent_card :if={@selected["name"] == "agent_card"} id="specimen-task" title="Fix token refresh expiry handling" issue="SF-142" worker="Wraith-01" status={@variant} progress={if @variant == "complete", do: 100, else: if(@variant == "queued", do: 0, else: 42)} />
                  <.plan :if={@selected["name"] == "plan"} id="specimen-plan" steps={@steps} current={case @variant do "initial" -> 0; "complete" -> 3; _ -> 1 end}/>
                  <.tool_panel :if={@selected["name"] == "tool_panel"} id="specimen-tool" name="Repository verification" command="mix test test/auth/token_refresh_test.exs" status={@variant}><p>{case @variant do "failed" -> "1 test failed · expired token did not refresh"; "running" -> "Running regression coverage…"; _ -> "12 sample tests passed · 0 failures" end}</p></.tool_panel>
                  <div :if={@selected["name"] == "approval"}><.approval id="specimen-approval" decision={@decision}/><button class="secondary specimen-reset" phx-click="reset_specimen">Reset decision</button><p class="muted small">Isolated demo decision. Does not affect the operations run.</p></div>
                  <div :if={@selected["name"] == "log_viewer"}><.log_viewer id="specimen-output"><div :for={{id, log} <- @streams.specimen_logs} id={id} class="log-line"><span class="log-index">{log.id}</span><span>{log.text}</span></div></.log_viewer><button class="secondary specimen-reset" phx-click="append_log">Append sample output</button></div>
                  <div :if={@selected["name"] == "message_actions"} class="stack"><.message_actions {Map.merge(Liveforge.MessageActions.fixture(@variant), %{id: "specimen-message-actions", context_token: @observe_context, source_revision: @observe_followup.source_revision})}/><.event_inspector :if={@observe_event} id="specimen-message-inspector" event={@observe_event}/>{LiveforgeWeb.ObservationLive.followup_panel(assigns)}</div>
                  <.session_conversation :if={@selected["name"] == "session_conversation"} id="specimen-conversation" messages={LiveforgeWeb.ObservationLive.conversation_fixture(@variant, @observe_projection.messages)} selected_id={@observe_selected} context_token={@observe_context}/>
                  <div :if={@selected["name"] == "session_observation"}>{LiveforgeWeb.ObservationLive.render_content(assigns)}</div>
                  <.overlay_primitives :if={@selected["name"] == "overlay_primitives"} id="specimen-overlays" state={@workbench_overlays}/>
                  <.resizable_workspace :if={@selected["name"] == "resizable_workspace"} {Map.merge(@workbench_workspace, %{id: "specimen-split", context_token: @workspace_context_token, receipt: @workspace_state.receipt})}/>
                  <.operations_table :if={@selected["name"] == "data_table"} id="specimen-data-table" {@operations_table}/>
                  <.navigation_sidebar :if={@selected["name"] == "navigation_sidebar"} id="specimen-sidebar" current_path="/factory" variant={@variant}/>
                  <.questionnaire :if={@selected["name"] == "questionnaire"} id="specimen-questionnaire" state={@workbench_clarifications}/>
                  <.theme_picker :if={@selected["name"] == "theme_picker"} id="specimen-theme" show_label={true}/>
                  <.brand_logo :if={@selected["name"] == "brand_logo"} {Map.put(LiveforgeWeb.BrandFixtures.fixture("brand_logo", @variant), :id, "specimen-logo")}/>
                  <.loading_indicator :if={@selected["name"] == "loading_indicator"} {Map.put(LiveforgeWeb.BrandFixtures.fixture("loading_indicator", @variant), :id, "specimen-loading")}/>
                  <.login_form :if={@selected["name"] == "login_form"} id="specimen-login" state={@login_preview}/>
                  <div :if={@selected["name"] == "login_screen"}><a class="catalog-action" href="/login">Open full login preview ↗</a>{LiveforgeWeb.LoginLive.render_content(assigns)}</div>
                  <.rich_response :if={@selected["name"] == "rich_response"} {Map.put(Liveforge.RichResponse.fixture(@variant), :id, "specimen-rich-response")}/>
                  <.streaming_response :if={@selected["name"] == "streaming_response"} id="specimen-response" {@workbench_response}/>
                  <.test_results :if={@selected["name"] == "test_results"} {Map.merge(@workbench_tests, %{id: "specimen-test-results", filter_event: "diagnostic_filter"})}/>
                  <.stack_trace :if={@selected["name"] == "stack_trace"} {Map.merge(@workbench_stack, %{id: "specimen-stack-trace", select_event: "diagnostic_frame"})}/>
                  <.sources :if={@selected["name"] == "sources"} {Map.put(@workbench_sources, :id, "specimen-sources")}/>
                  <.inline_citation :if={@selected["name"] == "inline_citation"} {Map.put(@workbench_citation, :id, "specimen-citation")}/>
                  <.checkpoint :if={@selected["name"] == "checkpoint"} id="specimen-checkpoint" state={@workbench_turns}/>
                  <div :if={@selected["name"] == "suggestions"} class="stack"><.suggestions id="specimen-suggestions" state={@workbench_turns}/><.prompt_input id="suggestion-composer" state={@workbench_prompt}/></div>
                  <.prompt_input :if={@selected["name"] == "prompt_input"} id="specimen-prompt" state={@workbench_prompt}/>
                  <.attachments :if={@selected["name"] == "attachments"} id="specimen-attachments" state={@workbench_prompt}/>
                  <div :if={@selected["name"] == "ai_workbench"}>{LiveforgeWeb.WorkbenchLive.render_content(assigns)}</div>
                  <.task_queue :if={@selected["name"] == "task_queue"} {Map.put(@workflow_queue, :id, "specimen-queue")}/>
                  <.run_history :if={@selected["name"] == "run_history"} {Map.put(@workflow_history, :id, "specimen-history")}/>
                  <.artifact_browser :if={@selected["name"] == "artifact_browser"} {Map.merge(@workflow_artifact, %{id: "specimen-artifacts", on_select: "artifact_select"})}/>
                  <.verification_checks :if={@selected["name"] == "verification_checks"} {Map.put(@workflow_checks, :id, "specimen-checks")}/>
                  <div :if={@selected["name"] == "factory_workspace"}>{LiveforgeWeb.FactoryLive.render_content(assigns)}</div>
                  <.subagent_activity :if={@selected["name"] == "subagent_activity"} id="specimen-subagents" {Liveforge.FactoryInsights.attributes("subagent_activity", @variant)}/>
                  <.context_metrics :if={@selected["name"] == "context_metrics"} id="specimen-context" {Liveforge.FactoryInsights.attributes("context_metrics", @variant)}/>
                  <.command_palette :if={@selected["name"] == "command_palette"} {Map.put(LiveforgeWeb.NavigationComponents.attributes("command_palette", @variant), :id, "specimen-command")}/>
                  <.advanced_forms :if={@selected["name"] == "advanced_forms"} id="specimen-settings" values={@navigation_values} errors={@navigation_errors} notice={@navigation_notice} readonly={@navigation_readonly}/>
                  <.monitoring_charts :if={@selected["name"] == "monitoring_charts"} {Map.put(Liveforge.Monitoring.fixture("monitoring_charts", @variant), :id, "specimen-monitoring")}/>
                  <div :if={@selected["name"] == "notifications"} class="stack petal-scope"><.notifications id="specimen-notifications" entries={@notification_entries} filter={@notification_filter}/><PetalComponents.Button.button :if={@notification_entries != []} phx-click="notification_action" phx-value-action="toast" phx-value-id={hd(@notification_entries).id}>Preview latest toast</PetalComponents.Button.button><.toast_group id="catalog-toast-group"/></div>
                  <.session_controls :if={@selected["name"] == "intervention_controls"} id="specimen-controls" state={@control_state} feedback={@control_feedback}/>
                  <.foundation_controls :if={@selected["name"] == "foundation_controls"} id="specimen-foundation" disabled={@variant == "disabled"} model={@foundation_model} notice={@foundation_notice}/>
                  <.chat_thread :if={@selected["name"] == "chat_thread"} id="specimen-chat" messages={@messages}/>
                  <.activity_orb :if={@selected["name"] == "activity_orb"} id="specimen-activity" running={@variant == "running"}/>
                  <div :if={@selected["name"] == "session_list"}><.session_list id="specimen-session-list" sessions={if @variant == "empty", do: [], else: Liveforge.SessionBrowser.filter_sessions("", @variant)}/><a class="catalog-action specimen-reset" href="/sessions">Open session explorer ↗</a></div>
                  <.output_controls :if={@selected["name"] == "output_controls"} id="specimen-structured-output" lines={if @variant == "empty", do: [], else: Liveforge.SessionBrowser.filter_output(Liveforge.SessionBrowser.output("sf-142"), @output_query, @output_channel)} query={@output_query} channel={@output_channel}/>
                  <.code_block :if={@selected["name"] == "code_block"} id="specimen-code" {Liveforge.ReviewFixtures.attributes("code_block", @variant)}/>
                  <div :if={@selected["name"] == "file_tree"} class="stack"><.file_tree id="specimen-file-tree" files={Liveforge.ReviewFixtures.attributes("file_tree", @variant).files} selected_id={@review_file.id} on_select="select_file"/><.diff_viewer :if={@variant != "empty"} id="specimen-selected-diff" file={@review_file}/></div>
                  <.diff_viewer :if={@selected["name"] == "diff_viewer"} id="specimen-diff" {Liveforge.ReviewFixtures.attributes("diff_viewer", @variant)}/>
                  <div :if={@selected["name"] == "trace"} class="stack"><.trace id="specimen-trace" entries={Liveforge.ReviewFixtures.attributes("trace", @variant).entries} on_select="select_event"/><.event_inspector id="specimen-trace-event" event={@selected_event}/></div>
                  <.session_header :if={@selected["name"] == "session_header"} id="specimen-session-header" title="Fix token refresh expiry handling" issue="SF-142" repository="software-factory" branch="feat/token-refresh" worker="Wraith-01" status={@variant} activity="Running regression tests in an isolated workspace" />
                  <.execution_timeline :if={@selected["name"] == "execution_timeline"} id="specimen-timeline" events={if @variant == "empty", do: [], else: Liveforge.SessionFixtures.events()} selected_id={if @selected_event, do: @selected_event.id, else: nil} on_select="select_event"/>
                  <.event_inspector :if={@selected["name"] == "event_inspector"} id="specimen-inspector" event={@selected_event}/>
                  <div :if={@selected["name"] == "session_workspace"} class="session-preview"><p class="muted small session-preview-note">Select any timeline event to inspect its matching payload. Open /sessions for the session list and correlated stdout/stderr. Fixtures only; no agent is connected.</p><.session_header id="session-summary" title="Fix token refresh expiry handling" issue="SF-142" repository="software-factory" branch="feat/token-refresh" worker="Wraith-01" status={@control_state.status} activity={@control_state.notice}/><.session_controls id="catalog-workspace-controls" state={@control_state} feedback={@control_feedback}/><div class="session-panels"><.execution_timeline id="session-timeline" events={Liveforge.SessionFixtures.events()} selected_id={if @selected_event, do: @selected_event.id, else: nil} on_select="select_event"/><.event_inspector id="session-inspector" event={@selected_event}/></div></div>
                  <div :if={@selected["name"] == "operations_console"} class="stack"><p class="muted small">Three-panel composition sample. Open the complete screen for all seven components and live simulation.</p><.agent_card id="composed-task" title="Fix token refresh expiry handling" issue="SF-142" worker="Wraith-01" progress={42}/><.plan id="composed-plan" steps={@steps} current={1}/><.tool_panel id="composed-tool" name="Verification" command="mix test"><p>12 sample tests passed</p></.tool_panel><.link navigate="/" class="catalog-action">Open complete operations screen ↗</.link></div>
                  <LiveforgeWeb.DirectorySpecimens.specimen :if={@selected["name"] in LiveforgeWeb.DirectorySpecimens.names()} name={@selected["name"]} variant={@variant} />
                  <LiveforgeWeb.PrimitiveExamples.specimen :if={@selected["name"] in LiveforgeWeb.PrimitiveExamples.names()} name={@selected["name"]} variant={@variant} values={@primitive_values} errors={@primitive_errors} notice={@primitive_notice} interactive={true} />
                  <LiveforgeWeb.DeliverySpecimens.specimen :if={@selected["name"] in LiveforgeWeb.DeliverySpecimens.names()} name={@selected["name"]} variant={@variant} />
                  <div :if={!@selected["preview"]} class="planned-placeholder"><span class="eyebrow">{@selected["priority"]} / NOT IMPLEMENTED</span><h3>No component source or preview yet</h3><p class="muted">{@selected["next_gap"]}</p><p class="small muted">This is an inventory entry, not a working component.</p></div>
                </div>
              </div>
              <aside class="card specimen-contract" aria-label="Component contract"><div class="section-head"><h3>Contract & readiness</h3></div><div class="contract-body"><span class="eyebrow">USED IN</span><p>{@selected["used_in"]}</p><span class="eyebrow">VALIDATION</span><p class="muted">{@selected["validation"]}</p><span class="eyebrow">NEXT GAP</span><p class="muted">{@selected["next_gap"]}</p><div :if={@selected["source"]}><.link :if={@selected["storybook_path"]} href={@selected["storybook_path"]} class="catalog-action">Open in PhoenixStorybook ↗</.link><span class="eyebrow">SOURCE</span><p class="mono small">{@selected["source"]}</p></div><div :if={@selected["attributes"] != []}><span class="eyebrow">ATTRIBUTES</span><div class="contract-attributes"><code :for={attr <- @selected["attributes"]}>{attr}</code></div></div><div :if={@selected["hook"]}><span class="eyebrow">BROWSER HOOK</span><p class="mono small">{@selected["hook"]}</p></div><div :if={@selected["includes"]}><span class="eyebrow">COMPOSED FROM</span><div class="composition-links"><.link :for={name <- @selected["includes"]} patch={catalog_url(%{"id" => name})}>{Catalog.find(name)["title"]} ↗</.link></div></div><details :if={@selected["usage"] != ""} open><summary>Usage example</summary><pre><code>{@selected["usage"]}</code></pre></details></div></aside>
            </div>
          </section>
          <div id="catalog-results-count" class="catalog-results muted small" role="status">Showing {length(@entries)} of {@counts.total} entries</div>
          <div :if={@entries == []} class="card catalog-empty"><h2>No matching entries</h2><p class="muted">Try another search or clear the filters.</p><.link patch="/gallery" class="catalog-action">Clear filters</.link></div>
          <section :for={group <- @groups} :if={Enum.any?(@entries, &(&1["group"] == group))} class="catalog-group" aria-label={group}>
            <div class="section-title"><h2>{group}</h2><span class="muted small">{Enum.count(@entries, &(&1["group"] == group))} entries</span></div>
            <div class="catalog-cards"><.link :for={entry <- Enum.filter(@entries, &(&1["group"] == group))} patch={catalog_url(Map.put(@params, "id", entry["name"]))} id={"entry-#{entry["name"]}"} class={"card catalog-card #{if @selected && @selected["name"] == entry["name"], do: "selected", else: ""}"}>
              <div class="row"><span class="eyebrow">{entry["kind"]}</span><span class={"build-stage stage-#{entry["stage"]}"}>{entry["stage"]}</span></div><h3>{entry["title"]}</h3><p class="muted">{entry["description"]}</p><div class="catalog-card-footer"><span class="small muted">{if entry["preview"], do: "#{length(entry["variants"])} variations · inspect source contract", else: "#{entry["priority"]} · preview not built"}</span><span aria-hidden="true">↗</span></div>
            </.link></div>
          </section>
          <footer class="main-footer muted small"><span>Inventory from registry/components.json</span><span>Prototype = source + example · Planned = not built · Ready = release checks passed</span></footer>
        </main>
      </div>
    </div>
    """
  end
end
