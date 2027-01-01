defmodule FactoryConsole.GuildFixtures do
  @moduledoc """
  Deterministic guild fixtures. The verified quest mirrors the synthetic
  outcome in `docs/fixtures/factory-outcome-evidence.json`; the AS-104 quest
  uses only the real check and merge facts recorded in
  `docs/fixtures/as-104-outcome-replay.json`, with human acceptance unknown.
  Neither fixture is a host-journal export.
  """

  alias FactoryConsole.Guild

  @verified_outcome %{
    id: "linear:00000000-0000-4000-8000-000000000104",
    issue: "AS-104",
    worker_id: "worker:builder-1",
    criteria_revision: "fixture-criteria-v1",
    policy_version: "factory-outcome@1",
    required_criteria: ["release_status_documented"],
    required_checks: [%{workflow: "Quality", job: "Repository quality"}],
    repository_id: "123456",
    pr_number: 42,
    base_ref: "main",
    candidate_sha: String.duplicate("a", 40)
  }

  @real_outcome %{
    id: "linear:4d9b1c0c-4473-4a62-9105-afe0ae0020d4",
    issue: "AS-104",
    worker_id: "worker:builder-1",
    criteria_revision: "as-104-criteria-v1",
    policy_version: "factory-outcome@1",
    required_criteria: ["release_status_documented"],
    required_checks: [%{workflow: "Quality", job: "Repository quality"}],
    repository_id: "1443803982",
    pr_number: 30,
    base_ref: "main",
    candidate_sha: "1df9120b75a33230f86fd8bd9a03094fc9ca4bb0"
  }

  def verified_outcome, do: @verified_outcome
  def real_outcome, do: @real_outcome

  def verified_observations do
    [
      event(
        @verified_outcome,
        "criterion.accepted",
        "factory_host",
        "criterion:decision-1:release_status_documented",
        ~U[2026-01-01 12:00:00Z],
        %{
          kind: "human_operator",
          id: "operator:fixture-reviewer"
        },
        [
          %{
            kind: "criterion_decision",
            id: "decision-1",
            criterion_id: "release_status_documented",
            criteria_revision: "fixture-criteria-v1"
          }
        ]
      ),
      event(
        @verified_outcome,
        "check.completed",
        "github",
        "repo:123456:check:300:revision:1",
        ~U[2026-01-01 12:01:00Z],
        %{
          kind: "authenticated_adapter",
          id: "adapter:github"
        },
        [
          %{
            kind: "check_run",
            id: "300",
            repository_id: "123456",
            pr_number: 42,
            workflow: "Quality",
            job: "Repository quality",
            conclusion: "success"
          }
        ]
      ),
      event(
        @verified_outcome,
        "review.accepted",
        "factory_host",
        "candidate-review:decision-2:revision:1",
        ~U[2026-01-01 12:02:00Z],
        %{
          kind: "human_operator",
          id: "operator:fixture-reviewer"
        },
        [
          %{
            kind: "candidate_review",
            id: "decision-2",
            repository_id: "123456",
            pr_number: 42,
            criteria_revision: "fixture-criteria-v1",
            decision: "accepted"
          }
        ]
      ),
      event(
        @verified_outcome,
        "merge.observed",
        "github",
        "repo:123456:pr:42:merge:#{String.duplicate("b", 40)}",
        ~U[2026-01-01 12:03:00Z],
        %{
          kind: "authenticated_adapter",
          id: "adapter:github"
        },
        [
          %{
            kind: "pull_request_merge",
            id: "42",
            repository_id: "123456",
            pr_number: 42,
            base_ref: "main",
            merge_sha: String.duplicate("b", 40)
          }
        ]
      )
    ]
  end

  def real_observations do
    [
      event(
        @real_outcome,
        "check.completed",
        "github",
        "repo:1443803982:check:45095133682:revision:1",
        ~U[2026-11-23 01:34:58Z],
        %{
          kind: "authenticated_adapter",
          id: "adapter:github"
        },
        [
          %{
            kind: "check_run",
            id: "45095133682",
            repository_id: "1443803982",
            pr_number: 30,
            workflow: "Quality",
            job: "Repository quality",
            conclusion: "success"
          }
        ]
      ),
      event(
        @real_outcome,
        "merge.observed",
        "github",
        "repo:1443803982:pr:30:merge:8a53079d0119b8fb4c2d8490d284d77b90f36e11",
        ~U[2026-11-23 01:36:30Z],
        %{
          kind: "authenticated_adapter",
          id: "adapter:github"
        },
        [
          %{
            kind: "pull_request_merge",
            id: "30",
            repository_id: "1443803982",
            pr_number: 30,
            base_ref: "main",
            merge_sha: "8a53079d0119b8fb4c2d8490d284d77b90f36e11"
          }
        ]
      )
    ]
  end

  def worker do
    Guild.project_worker("worker:builder-1", "Builder", [
      %{provider: "codex", session_id: "session-codex-1", occurred_at: ~U[2026-01-01 11:59:00Z]},
      %{provider: "grok", session_id: "session-grok-1", occurred_at: ~U[2026-01-01 12:04:00Z]}
    ])
  end

  defp event(outcome, kind, source, occurrence_key, occurred_at, verifier, evidence) do
    %{
      schema_version: 1,
      outcome_id: outcome.id,
      run_id: "run:00000000-0000-4000-8000-000000000001",
      attempt_id: "attempt:00000000-0000-4000-8000-000000000002",
      candidate_sha: outcome.candidate_sha,
      policy_version: "factory-outcome@1",
      event_id: nil,
      kind: kind,
      source: source,
      occurrence_key: occurrence_key,
      occurred_at: occurred_at,
      recorded_at: occurred_at,
      verifier: verifier,
      evidence: evidence
    }
  end
end
