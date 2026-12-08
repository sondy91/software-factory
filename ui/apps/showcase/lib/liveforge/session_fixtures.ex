defmodule Liveforge.SessionFixtures do
  @moduledoc "Deterministic emitted-activity fixtures used by the catalog and Storybook. No real tools execute."
  def events do
    [
      %{
        id: "evt-001",
        kind: "message",
        title: "Operator supplied the task",
        summary: "Fix token refresh expiry handling and request review before publishing.",
        time: "13:42:01",
        status: "complete",
        input: "Keep the change scoped to the authentication boundary."
      },
      %{
        id: "evt-002",
        kind: "tool",
        title: "Inspect authentication modules",
        summary: "Found the expiry boundary in three affected files.",
        time: "13:42:04",
        status: "complete",
        duration: "0.18s",
        exit_code: 0,
        input: %{command: "rg token_expired lib/auth", cwd: "/workspace/software-factory"},
        output: "lib/auth/token.ex:42: token_expired?(token)"
      },
      %{
        id: "evt-003",
        kind: "tool",
        title: "Run regression tests",
        summary: "The expired-token fallback did not request a fresh session.",
        time: "13:42:12",
        status: "failed",
        duration: "0.42s",
        exit_code: 1,
        input: %{
          command: "mix test test/auth/token_refresh_test.exs",
          cwd: "/workspace/software-factory"
        },
        output: "11 tests passed · 1 failed",
        stderr: "Assertion failed: expected refresh_session/1 to be called for expired token."
      },
      %{
        id: "evt-004",
        kind: "message",
        title: "Agent reported the next step",
        summary:
          "The failure reproduces the issue. Updating the refresh fallback before rerunning coverage.",
        time: "13:42:13",
        status: "running",
        output: "Emitted activity summary; no private reasoning transcript."
      },
      %{
        id: "evt-005",
        kind: "approval",
        title: "Publishing requires approval",
        summary: "Draft PR creation remains gated until verification completes.",
        time: "13:42:14",
        status: "awaiting",
        input: %{
          action: "github.create_pull_request",
          draft: true,
          scope: "one draft PR; no merge"
        }
      }
    ]
  end

  def event(id), do: Enum.find(events(), &(&1.id == id))
end
