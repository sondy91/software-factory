defmodule Liveforge.Workbench do
  @moduledoc "Local AI pattern playground state; no agent, network or file execution."
  alias Liveforge.{Diagnostics, Evidence, Prompt, Turns}

  @keys ~w(workbench_tests workbench_stack workbench_sources workbench_citation workbench_turns workbench_prompt workbench_clarifications workbench_response response_follow_demo workbench_overlays workbench_workspace workspace_state)a
  def keys, do: @keys

  def defaults do
    %{
      response_follow_demo: false,
      workbench_overlays: Liveforge.Overlays.attributes("overlay_primitives", "default").state,
      workbench_workspace: Liveforge.Workspace.fixture("default"),
      workspace_state: Liveforge.Workspace.initial_state(),
      workbench_response: Liveforge.ResponseState.fixture("streaming_response", "default"),
      workbench_clarifications:
        Liveforge.Clarifications.attributes("questionnaire", "default").state,
      workbench_tests: Diagnostics.fixture("test_results", "failed"),
      workbench_stack: Diagnostics.fixture("stack_trace", "default"),
      workbench_sources: Evidence.attributes("sources", "selected"),
      workbench_citation: Evidence.attributes("inline_citation", "default"),
      workbench_turns: Turns.attributes("checkpoint", "default").state,
      workbench_prompt: Prompt.attributes("prompt_input", "filled").state
    }
  end

  def gallery(name, variant) do
    state = defaults()

    case name do
      "overlay_primitives" ->
        %{state | workbench_overlays: Liveforge.Overlays.attributes(name, variant).state}

      "resizable_workspace" ->
        %{state | workbench_workspace: Liveforge.Workspace.fixture(variant)}

      "questionnaire" ->
        %{
          state
          | workbench_clarifications: Liveforge.Clarifications.attributes(name, variant).state
        }

      "streaming_response" ->
        %{state | workbench_response: Liveforge.ResponseState.fixture(name, variant)}

      "test_results" ->
        %{state | workbench_tests: Diagnostics.fixture(name, variant)}

      "stack_trace" ->
        %{state | workbench_stack: Diagnostics.fixture(name, variant)}

      "sources" ->
        %{state | workbench_sources: Evidence.attributes(name, variant)}

      "inline_citation" ->
        %{state | workbench_citation: Evidence.attributes(name, variant)}

      name when name in ~w(checkpoint suggestions) ->
        %{state | workbench_turns: Turns.attributes(name, variant).state}

      name when name in ~w(prompt_input attachments) ->
        %{state | workbench_prompt: Prompt.attributes(name, variant).state}

      _ ->
        state
    end
  end

  def transition(state, "overlay_event", params),
    do: %{state | workbench_overlays: Liveforge.Overlays.event(state.workbench_overlays, params)}

  def transition(state, "workspace_resize", params),
    do: %{
      state
      | workspace_state: Liveforge.Workspace.record_resize(state.workspace_state, params)
    }

  def transition(state, "questionnaire_event", params),
    do: %{
      state
      | workbench_clarifications:
          Liveforge.Clarifications.event(state.workbench_clarifications, params)
    }

  def transition(state, "diagnostic_filter", params) do
    tests = state.workbench_tests

    %{
      state
      | workbench_tests: %{
          tests
          | filter: Diagnostics.test_filter(tests.data, tests.filter, params)
        }
    }
  end

  def transition(state, "diagnostic_frame", params) do
    stack = state.workbench_stack

    %{
      state
      | workbench_stack: %{
          stack
          | selected_frame: Diagnostics.select_frame(stack.data, stack.selected_frame, params)
        }
    }
  end

  def transition(state, "evidence_select", %{"id" => id}) do
    sources = state.workbench_sources
    canonical = Evidence.select(Evidence.normalize(sources.data).sources, id)

    if canonical do
      %{
        state
        | workbench_sources: %{sources | data: Map.put(sources.data, :selected_id, canonical)},
          workbench_citation: %{
            state.workbench_citation
            | data: Map.put(sources.data, :selected_id, canonical)
          }
      }
    else
      state
    end
  end

  def transition(state, "turn_checkpoint", params),
    do: %{state | workbench_turns: Turns.checkpoint_event(state.workbench_turns, params)}

  def transition(state, "turn_suggestion", params) do
    turns = Turns.normalize(state.workbench_turns)
    next = Turns.suggestion_event(%{turns | selected_suggestion: nil}, params)

    if is_binary(next.selected_suggestion) do
      %{
        state
        | workbench_turns: next,
          workbench_prompt:
            Prompt.transition(state.workbench_prompt, %{
              "action" => "prefill",
              "text" => next.selected_suggestion
            })
      }
    else
      state
    end
  end

  def transition(state, event, params)
      when event in ~w(prompt_change prompt_submit prompt_action) and is_map(params) do
    action =
      case event do
        "prompt_change" -> "update"
        "prompt_submit" -> "submit"
        _ -> Map.get(params, "action")
      end

    # Dedicated action controls may only add/remove known sample context.
    if event != "prompt_action" or action in ~w(add remove) do
      %{
        state
        | workbench_prompt:
            Prompt.transition(state.workbench_prompt, Map.put(params, "action", action))
      }
    else
      state
    end
  end

  def transition(state, _, _), do: state
end
