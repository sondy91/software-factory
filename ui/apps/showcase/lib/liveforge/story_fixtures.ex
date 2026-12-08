defmodule Liveforge.StoryFixtures do
  @moduledoc false
  alias PhoenixStorybook.Stories.Variation

  def variations(name) do
    for variant <- Liveforge.Catalog.find(name)["variants"] do
      {attrs, slots} = fixture(name, variant)

      %Variation{
        id: String.to_atom(variant),
        attributes: Map.put(attrs, :id, "story-#{name}-#{variant}"),
        slots: slots,
        note:
          "Fixture only. Stateful approvals, messages and output are wired in the catalog; the session composition is a live example."
      }
    end
  end

  defp fixture("overlay_primitives", variant),
    do: {Liveforge.Overlays.attributes("overlay_primitives", variant), []}

  defp fixture("resizable_workspace", variant), do: {Liveforge.Workspace.fixture(variant), []}

  defp fixture("data_table", variant), do: {Liveforge.Operations.table_fixture(variant), []}

  defp fixture("navigation_sidebar", variant),
    do: {%{variant: variant, current_path: "/factory"}, []}

  defp fixture("questionnaire", variant),
    do: {Liveforge.Clarifications.attributes("questionnaire", variant), []}

  defp fixture("rich_response", variant), do: {Liveforge.RichResponse.fixture(variant), []}

  defp fixture("streaming_response", variant),
    do: {Liveforge.ResponseState.fixture("streaming_response", variant), []}

  defp fixture(name, variant) when name in ~w(test_results stack_trace),
    do: {Liveforge.Diagnostics.fixture(name, variant), []}

  defp fixture(name, variant) when name in ~w(sources inline_citation),
    do: {Liveforge.Evidence.attributes(name, variant), []}

  defp fixture(name, variant) when name in ~w(checkpoint suggestions),
    do: {Liveforge.Turns.attributes(name, variant), []}

  defp fixture(name, variant) when name in ~w(prompt_input attachments),
    do: {Liveforge.Prompt.attributes(name, variant), []}

  defp fixture(name, variant) when name in ~w(task_queue run_history),
    do: {Liveforge.Delivery.attributes(name, variant), []}

  defp fixture("artifact_browser", variant),
    do: {Liveforge.Artifacts.attributes("artifact_browser", variant), []}

  defp fixture("verification_checks", variant),
    do: {Liveforge.Verification.fixture("verification_checks", variant), []}

  defp fixture(name, variant) when name in ~w(subagent_activity context_metrics),
    do: {Liveforge.FactoryInsights.attributes(name, variant), []}

  defp fixture(name, variant) when name in ~w(command_palette advanced_forms),
    do: {LiveforgeWeb.NavigationComponents.attributes(name, variant), []}

  defp fixture(name, variant) when name in ~w(notifications monitoring_charts),
    do: {Liveforge.Monitoring.fixture(name, variant), []}

  defp fixture("intervention_controls", variant),
    do:
      {%{
         state:
           if(variant == "empty", do: nil, else: Liveforge.SessionControlState.fixture(variant))
       }, []}

  defp fixture(name, variant) when name in ~w(code_block trace file_tree diff_viewer),
    do: {Liveforge.ReviewFixtures.attributes(name, variant), []}

  defp fixture("session_list", v),
    do:
      {%{
         sessions: if(v == "empty", do: [], else: Liveforge.SessionBrowser.filter_sessions("", v))
       }, []}

  defp fixture("output_controls", v),
    do:
      {%{
         lines:
           if(v == "empty",
             do: [],
             else:
               Liveforge.SessionBrowser.filter_output(
                 Liveforge.SessionBrowser.output("sf-142"),
                 "",
                 v
               )
           ),
         channel: if(v in ~w(stdout stderr), do: v, else: "all")
       }, []}

  defp fixture("agent_card", v),
    do:
      {%{
         title: "Fix token refresh expiry handling",
         issue: "SF-142",
         worker: "Wraith-01",
         status: v,
         progress: if(v == "complete", do: 100, else: 42)
       }, []}

  defp fixture("plan", v),
    do:
      {%{
         steps: [
           %{title: "Inspect repository", detail: "Read issue and policies"},
           %{title: "Implement change", detail: "Add regression coverage"},
           %{title: "Request review", detail: "Publish only after approval"}
         ],
         current:
           case v do
             "initial" -> 0
             "complete" -> 3
             _ -> 1
           end
       }, []}

  defp fixture("tool_panel", v),
    do:
      {%{name: "Repository verification", command: "mix test", status: v},
       ["<p>Fixture output: #{v}</p>"]}

  defp fixture("approval", v), do: {%{decision: v}, []}

  defp fixture("log_viewer", v),
    do:
      {%{},
       if(v == "empty",
         do: ["<div id=\"empty-log-entry\" class=\"sr-only\">No log entries</div>"],
         else: [
           "<div id=\"story-log-line\" class=\"log-line\">stdout · fixture worker ready</div>"
         ]
       )}

  defp fixture("chat_thread", v),
    do:
      {%{
         messages:
           if(v == "empty",
             do: [],
             else: [
               %{role: "Austin", text: "Keep this change scoped."},
               %{role: "Wraith-01", text: "Preparing regression coverage."}
             ]
           )
       }, []}

  defp fixture("activity_orb", v), do: {%{running: v == "running"}, []}

  defp fixture("session_header", v),
    do:
      {%{
         title: "Fix token refresh expiry handling",
         issue: "SF-142",
         repository: "software-factory",
         branch: "feat/token-refresh",
         worker: "Wraith-01",
         status: v,
         activity: "Inspecting the authentication boundary"
       }, []}

  defp fixture("execution_timeline", v),
    do:
      {%{
         events:
           if(v == "empty",
             do: [],
             else: Liveforge.SessionFixtures.events()
           )
       }, []}

  defp fixture("event_inspector", v),
    do:
      {%{
         event:
           case v do
             "empty" -> nil
             "message" -> Liveforge.SessionFixtures.event("evt-001")
             "approval" -> Liveforge.SessionFixtures.event("evt-005")
             _ -> Liveforge.SessionFixtures.event("evt-003")
           end
       }, []}
end
