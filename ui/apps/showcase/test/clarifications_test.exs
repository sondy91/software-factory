defmodule Liveforge.ClarificationsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Clarifications

  defp state, do: Clarifications.attributes("questionnaire", "default").state

  defp params(s, action, answers \\ %{}),
    do: %{
      "action" => action,
      "questionnaire_id" => s.id,
      "expected_revision" => s.revision,
      "answers" => answers
    }

  defp answers, do: %{"goal" => "launch", "priorities" => ["quality"], "context" => "hello"}

  test "required and selection limits produce errors; valid submit creates one-shot receipt" do
    s = state()
    invalid = Clarifications.event(s, params(s, "submit"))
    assert invalid.errors["goal"] && invalid.errors["priorities"]

    too_many =
      Clarifications.event(
        s,
        params(s, "submit", %{answers() | "priorities" => ~w(speed quality cost)})
      )

    assert too_many.errors["priorities"] =~ "no more"
    complete = Clarifications.event(s, params(s, "submit", answers()))
    assert complete.completed && complete.receipt
    assert complete.revision == s.revision + 1
    assert Clarifications.event(complete, params(s, "submit", answers())) == complete
    reset = Clarifications.event(complete, params(complete, "reset"))
    refute reset.completed
    assert reset.answers == %{}
    assert reset.revision == complete.revision + 1
  end

  test "rejects unknown questions, options, stale requests, and server policy restrictions" do
    s = state()

    for bad <- [
          Map.put(answers(), "unknown", "value"),
          %{answers() | "goal" => "other"},
          %{answers() | "priorities" => ["other"]},
          %{answers() | "priorities" => ["quality", "quality"]}
        ] do
      assert Clarifications.event(s, params(s, "submit", bad)) == s
    end

    assert Clarifications.event(s, %{params(s, "submit", answers()) | "expected_revision" => 0}) ==
             s

    assert Clarifications.event(s, %{params(s, "submit", answers()) | "questionnaire_id" => "old"}) ==
             s

    for flag <- [:readonly, :disconnected] do
      restricted = Map.put(s, flag, true)

      assert Clarifications.event(restricted, params(restricted, "submit", answers())) ==
               restricted

      assert Clarifications.event(restricted, params(restricted, "reset")) == restricted
    end
  end

  test "normalization bounds and detaches IDs, labels, and selections" do
    backing = String.duplicate("x", 10_000) <> "valid"
    part = binary_part(backing, 10_000, 5)

    questions = [
      %{
        id: part,
        label: String.duplicate("é", 400),
        type: "single",
        options: [%{id: "a", label: "A"}, %{id: "a", label: "duplicate"}]
      }
      | for(n <- 1..30, do: %{id: "q#{n}", type: "text", label: "Question"})
    ]

    s = Clarifications.normalize(%{id: part, questions: questions})
    assert length(s.questions) == 12
    assert length(hd(s.questions).options) == 1
    assert String.length(hd(s.questions).label) == 300
    assert :binary.referenced_byte_size(s.id) < byte_size(backing)
    assert :binary.referenced_byte_size(hd(s.questions).id) < byte_size(backing)

    assert Clarifications.normalize(%{
             questions: [%{id: String.duplicate("a", 81), type: "text", label: "No"}]
           }).questions == []
  end

  test "render escapes server text and associates errors" do
    s = state()
    [first | rest] = s.questions
    s = %{s | questions: [%{first | label: "<script>alert(1)</script>"} | rest]}
    s = Clarifications.event(s, params(s, "submit"))

    html =
      render_component(&LiveforgeWeb.ClarificationComponents.questionnaire/1, %{
        id: "test-q",
        state: s
      })

    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
    assert html =~ ~s(aria-describedby="test-q-goal-error")
    assert html =~ ~s(id="test-q-goal-error")
    assert html =~ "<legend>"
  end
end
