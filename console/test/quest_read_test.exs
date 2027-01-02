defmodule FactoryConsole.QuestReadTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.QuestRead

  @issue_id "11111111-1111-1111-1111-111111111111"
  @candidate String.duplicate("a", 40)
  @merge_sha String.duplicate("b", 40)

  setup do
    root =
      Path.join(System.tmp_dir!(), "factory-quest-read-#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root}
  end

  defp state_with(attempts, observations \\ []) do
    %{
      "schema_version" => 1,
      "run_id" => "AS-180-0123456789abcdef",
      "issue_id" => @issue_id,
      "issue_key" => "AS-180",
      "status" => "delivering",
      "attempts" => attempts,
      "quest" => %{
        "schema_version" => 1,
        "status" => "unverified",
        "outcome" => %{
          "id" => "linear:#{@issue_id}",
          "criteria_revision" => "crit-v1",
          "required_criteria" => ["first"],
          "policy_version" => "factory-outcome@1",
          "repository_id" => "123456",
          "pr_number" => 42,
          "base_ref" => "main",
          "candidate_sha" => @candidate,
          "required_checks" => [%{"workflow" => "Quality", "job" => "Repository quality"}]
        },
        "observations" => observations
      }
    }
  end

  defp attempt(number, model, provider) do
    %{
      "attempt" => number,
      "status" => "finished",
      "started_at" => "2027-01-02T06:00:00Z",
      "ended_at" => "2027-01-02T07:00:00Z",
      "worker" => %{
        "worker_id" => "worker-0123456789abcdef",
        "assignment" => %{
          "assignment_id" => "assignment-#{number}",
          "harness" => "codex",
          "model" => model,
          "provider" => provider,
          "source" => "dispatch"
        }
      }
    }
  end

  defp observation(kind, source, verifier, evidence) do
    %{
      "schema_version" => 1,
      "outcome_id" => "linear:#{@issue_id}",
      "run_id" => "run:AS-180-0123456789abcdef",
      "attempt_id" => "attempt:1",
      "candidate_sha" => @candidate,
      "policy_version" => "factory-outcome@1",
      "event_id" => kind,
      "kind" => kind,
      "source" => source,
      "occurrence_key" => "#{kind}:1",
      "occurred_at" => "2027-01-02T07:30:00Z",
      "recorded_at" => "2027-01-02T07:30:00Z",
      "verifier" => verifier,
      "evidence" => [evidence]
    }
  end

  test "projects a real run-state quest with two runtime assignments" do
    attempts = [
      attempt(1, "gpt-6.1-terra", "openai"),
      attempt(2, "glimmer1.5:30b-128k", "local")
    ]

    observations = [
      observation(
        "criterion.accepted",
        "factory_host",
        %{"kind" => "human_operator", "id" => "operator:austin"},
        %{
          "kind" => "criterion_decision",
          "id" => "d1",
          "criterion_id" => "first",
          "criteria_revision" => "crit-v1"
        }
      ),
      observation(
        "check.completed",
        "github",
        %{"kind" => "authenticated_adapter", "id" => "gh-cli"},
        %{
          "kind" => "check_run",
          "id" => "1",
          "repository_id" => "123456",
          "pr_number" => 42,
          "workflow" => "Quality",
          "job" => "Repository quality",
          "conclusion" => "success"
        }
      ),
      observation(
        "review.accepted",
        "factory_host",
        %{"kind" => "human_operator", "id" => "operator:austin"},
        %{
          "kind" => "candidate_review",
          "id" => "r1",
          "repository_id" => "123456",
          "pr_number" => 42,
          "criteria_revision" => "crit-v1",
          "decision" => "accepted"
        }
      ),
      observation(
        "merge.observed",
        "github",
        %{"kind" => "authenticated_adapter", "id" => "gh-cli"},
        %{
          "kind" => "pull_request_merge",
          "id" => "42",
          "repository_id" => "123456",
          "pr_number" => 42,
          "base_ref" => "main",
          "merge_sha" => @merge_sha
        }
      )
    ]

    assert {:ok, projection} = QuestRead.from_state(state_with(attempts, observations))
    assert projection.issue == "AS-180"
    assert projection.worker_id == "worker-0123456789abcdef"
    assert projection.quest.state == :verified
    assert projection.quest.missing == []

    assert [
             %{attempt: 1, model: "gpt-6.1-terra", provider: "openai"},
             %{attempt: 2, model: "glimmer1.5:30b-128k", provider: "local"}
           ] =
             projection.assignments
  end

  test "a run-state without a quest is skipped, not fabricated" do
    assert QuestRead.from_state(%{"schema_version" => 1, "attempts" => []}) == :error
    assert QuestRead.from_state(%{"schema_version" => 2}) == :error
    assert QuestRead.from_state(%{}) == :error
  end

  test "load_roots reads run-state.json from a parent root", %{root: root} do
    dir = Path.join(root, "AS-180-0123456789abcdef")
    File.mkdir_p!(dir)

    File.write!(
      Path.join(dir, "run-state.json"),
      Jason.encode!(state_with([attempt(1, "glimmer1.5:30b-128k", "local")]))
    )

    assert {[%{issue: "AS-180", quest: %{state: :unverified}}], []} = QuestRead.load_roots([root])
  end

  test "load_roots rejects a symlinked run directory", %{root: root} do
    real = Path.join(root, "real")
    File.mkdir_p!(real)
    File.write!(Path.join(real, "run-state.json"), Jason.encode!(state_with([])))
    File.ln_s!(real, Path.join(root, "linked"))

    assert {projections, errors} = QuestRead.load_roots([root])
    assert [%{issue: "AS-180"}] = projections
    assert Enum.any?(errors, &(&1.reason =~ "symlink"))
  end
end
