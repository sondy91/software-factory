defmodule Liveforge.WorkbenchTest do
  use ExUnit.Case, async: false
  alias Liveforge.Workbench
  alias LiveforgeWeb.WorkbenchLive

  defp socket do
    {:ok, socket} =
      WorkbenchLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}})

    socket
  end

  test "all workbench surfaces render integrated patterns with unique DOM IDs" do
    for path <- ["/workbench", "/gallery/ai_workbench", "/storybook/examples/ai_workbench"] do
      response = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
      assert response.status == 200, path

      for text <- [
            "Test results",
            "Stack trace",
            "Sources",
            "Citation:",
            "Checkpoints",
            "Suggestions",
            "Your prompt",
            "Project brief",
            "no agent"
          ] do
        assert response.resp_body =~ text, "#{path}: #{text}"
      end

      ids = Regex.scan(~r/\sid="([^"]+)"/, response.resp_body) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids)), path
    end
  end

  test "diagnostic filters and frame selections reject forged values" do
    initial = Workbench.defaults()
    filtered = Workbench.transition(initial, "diagnostic_filter", %{"filter" => "failed"})
    assert filtered.workbench_tests.filter == "failed"

    assert Workbench.transition(filtered, "diagnostic_filter", %{"filter" => "foreign"}) ==
             filtered

    selected = Workbench.transition(filtered, "diagnostic_frame", %{"frame_id" => "router"})
    assert selected.workbench_stack.selected_frame == "router"

    assert Workbench.transition(selected, "diagnostic_frame", %{"frame_id" => "../../private"}) ==
             selected
  end

  test "source selections update citation only for known current sources" do
    initial = Workbench.defaults()
    selected = Workbench.transition(initial, "evidence_select", %{"id" => "tests"})
    assert selected.workbench_sources.data.selected_id == "tests"
    assert selected.workbench_citation.data.selected_id == "tests"

    for id <- ["not-a-source", nil, %{}] do
      assert Workbench.transition(selected, "evidence_select", %{"id" => id}) == selected
    end
  end

  test "suggestions prefill without submitting and forged repeat cannot replay old text" do
    initial = Workbench.defaults()

    selected =
      Workbench.transition(initial, "turn_suggestion", %{
        "action" => "select",
        "id" => "suggestion-1"
      })

    assert selected.workbench_prompt.text == "Summarize the changes"
    assert selected.workbench_prompt.receipts == []
    assert selected.workbench_prompt.revision > initial.workbench_prompt.revision

    edited =
      Workbench.transition(selected, "prompt_change", %{
        "text" => "My revised draft",
        "model" => "atlas",
        "web_search" => "false"
      })

    assert Workbench.transition(edited, "turn_suggestion", %{
             "action" => "select",
             "id" => "forged"
           }) == edited

    same_suggestion =
      Workbench.transition(edited, "turn_suggestion", %{
        "action" => "select",
        "id" => "suggestion-1"
      })

    assert same_suggestion.workbench_prompt.text == "Summarize the changes"
  end

  test "context changes preserve the draft and submit records only bounded local receipts" do
    initial = socket()

    {:noreply, drafted} =
      WorkbenchLive.handle_event(
        "prompt_change",
        %{"text" => "<script>review</script>", "model" => "atlas", "web_search" => "false"},
        initial
      )

    {:noreply, attached} =
      WorkbenchLive.handle_event("prompt_action", %{"action" => "add", "id" => "report"}, drafted)

    assert attached.assigns.workbench_prompt.text == "<script>review</script>"
    assert attached.assigns.workbench_prompt.attachments == ["brief", "report"]

    {:noreply, submitted} =
      WorkbenchLive.handle_event(
        "prompt_submit",
        %{"text" => "<script>review</script>", "model" => "atlas", "web_search" => "false"},
        attached
      )

    assert [%{attachments: ["brief", "report"]}] = submitted.assigns.workbench_prompt.receipts
    assert submitted.assigns.workbench_prompt.text == ""
    assert submitted.assigns.workbench_prompt.attachments == []

    html =
      WorkbenchLive.render_content(submitted.assigns)
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    assert html =~ "&lt;script&gt;review&lt;/script&gt;"
    refute html =~ "<script>review</script>"
  end

  test "checkpoint restore requires reviewed current revision and only changes demo turns" do
    initial = Workbench.defaults()
    review = %{"action" => "review", "id" => "checkpoint-1", "expected_revision" => "1"}
    confirm = %{review | "action" => "confirm"}
    assert Workbench.transition(initial, "turn_checkpoint", confirm) == initial

    restored =
      initial
      |> Workbench.transition("turn_checkpoint", review)
      |> Workbench.transition("turn_checkpoint", confirm)

    assert length(restored.workbench_turns.turns) == 2
    assert restored.workbench_turns.revision == 2
    assert restored.workbench_turns.receipt =~ "Restored"
    assert Workbench.transition(restored, "turn_checkpoint", confirm) == restored
    assert Map.drop(restored, [:workbench_turns]) == Map.drop(initial, [:workbench_turns])
  end

  test "readonly and disconnected prompt state is enforced in all handlers and Storybook" do
    for variant <- ["readonly", "disconnected"] do
      initial = socket()

      initial =
        Phoenix.Component.assign(
          initial,
          :workbench_prompt,
          Liveforge.Prompt.attributes("prompt_input", variant).state
        )

      before = initial.assigns.workbench_prompt

      for {event, params} <- [
            {"prompt_action", %{"action" => "add", "id" => "brief"}},
            {"prompt_submit", %{"text" => "Run", "model" => "atlas", "web_search" => "false"}},
            {"turn_suggestion", %{"action" => "select", "id" => "suggestion-1"}}
          ] do
        {:noreply, result} = Liveforge.Stories.AiWorkbench.handle_event(event, params, initial)
        assert result.assigns.workbench_prompt.text == before.text
        assert result.assigns.workbench_prompt.attachments == before.attachments
        assert result.assigns.workbench_prompt.receipts == []
      end
    end
  end
end
