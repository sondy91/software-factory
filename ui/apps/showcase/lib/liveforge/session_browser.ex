defmodule Liveforge.SessionBrowser do
  @moduledoc "Deterministic sessions and output queries for the prototype. No live agent transport."
  def sessions do
    [
      %{
        id: "sf-142",
        issue: "SF-142",
        title: "Fix token refresh expiry handling",
        worker: "Wraith-01",
        status: "running",
        branch: "feat/token-refresh",
        activity: "Investigating failed regression coverage",
        repository: "software-factory"
      },
      %{
        id: "sf-143",
        issue: "SF-143",
        title: "Publish queue retry policy",
        worker: "Wraith-02",
        status: "awaiting",
        branch: "feat/queue-retries",
        activity: "Waiting for operator approval",
        repository: "software-factory"
      },
      %{
        id: "sf-144",
        issue: "SF-144",
        title: "Repair workspace cleanup",
        worker: "Wraith-03",
        status: "failed",
        branch: "fix/workspace-cleanup",
        activity: "Verification failed; inspect stderr",
        repository: "software-factory"
      },
      %{
        id: "sf-145",
        issue: "SF-145",
        title: "Document worker lifecycle",
        worker: "Wraith-04",
        status: "complete",
        branch: "docs/worker-lifecycle",
        activity: "Draft ready for review",
        repository: "software-factory"
      }
    ]
  end

  def find(id), do: Enum.find(sessions(), &(&1.id == id))

  def filter_sessions(query, status, collection \\ sessions()) do
    query = String.downcase(String.trim(query))

    Enum.filter(collection, fn s ->
      status in ["", "all", s.status] and
        String.contains?(
          String.downcase(Enum.join([s.issue, s.title, s.worker, s.branch], " ")),
          query
        )
    end)
  end

  def events(id) do
    case find(id) do
      nil ->
        []

      %{id: "sf-142"} ->
        Liveforge.SessionFixtures.events()

      session ->
        outcome =
          case session.status do
            "failed" -> "failed"
            _ -> "complete"
          end

        [
          %{
            id: "evt-002",
            kind: "tool",
            title: "Inspect workspace",
            summary: session.title,
            time: "13:42:04",
            status: "complete",
            input: %{command: "git status --short", cwd: "/workspace/software-factory"},
            output: "Isolated branch: " <> session.branch,
            exit_code: 0
          },
          %{
            id: "evt-003",
            kind: "tool",
            title: "Verify scoped change",
            summary: session.activity,
            time: "13:42:12",
            status: outcome,
            input: %{command: "mix test"},
            output:
              if(outcome == "failed",
                do: "Cleanup regression failed",
                else: "Verification passed"
              ),
            stderr:
              if(outcome == "failed",
                do: "Assertion failed: workspace directory still exists",
                else: ""
              ),
            exit_code: if(outcome == "failed", do: 1, else: 0)
          },
          %{
            id: "evt-005",
            kind: "checkpoint",
            title: "Session checkpoint",
            summary: session.activity,
            time: "13:42:14",
            status: session.status
          }
        ]
    end
  end

  def output(session_id) do
    session = find(session_id)

    if session do
      failure = session.status in ["running", "failed"]

      [
        %{
          id: "#{session_id}-1",
          time: "13:42:01",
          channel: "stdout",
          text: "Worker #{session.worker} ready on #{session.branch}",
          event_id: "evt-002"
        },
        %{
          id: "#{session_id}-2",
          time: "13:42:04",
          channel: "stdout",
          text: session.title,
          event_id: "evt-002"
        },
        %{
          id: "#{session_id}-3",
          time: "13:42:12",
          channel: "stdout",
          text: "Running scoped verification",
          event_id: "evt-003"
        },
        %{
          id: "#{session_id}-4",
          time: "13:42:12",
          channel: if(failure, do: "stderr", else: "stdout"),
          text:
            if(failure,
              do:
                if(session_id == "sf-142",
                  do: "Assertion failed: expected refresh_session/1 for expired token",
                  else: "Assertion failed: workspace directory still exists"
                ),
              else: "Verification passed"
            ),
          event_id: "evt-003"
        },
        %{
          id: "#{session_id}-5",
          time: "13:42:13",
          channel: "stdout",
          text: session.activity,
          event_id: "evt-005"
        }
      ]
    else
      []
    end
  end

  def filter_output(lines, query, channel, event_id \\ "") do
    query = String.downcase(String.trim(query))

    Enum.filter(lines, fn line ->
      channel in ["", "all", line.channel] and event_id in ["", line.event_id] and
        String.contains?(String.downcase(line.text), query)
    end)
  end
end
