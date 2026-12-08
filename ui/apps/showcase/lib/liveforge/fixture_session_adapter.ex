defmodule Liveforge.FixtureSessionAdapter do
  @moduledoc "Deterministic local session replay; does not contact a worker or execute tools."
  @behaviour Liveforge.SessionFeedAdapter
  alias Liveforge.SessionBrowser

  @impl true
  def snapshot(id) do
    case SessionBrowser.find(id) do
      nil ->
        {:error, :not_found}

      session ->
        run_id = id <> "-run-1"
        attempt_id = id <> "-attempt-1"
        source = SessionBrowser.events(id)

        source =
          if Enum.any?(source, &(&1.kind == "message")),
            do: source,
            else: add_messages(source, session)

        logs = SessionBrowser.output(id)

        events =
          source
          |> Enum.flat_map(fn event ->
            event =
              Map.update!(event, :kind, fn kind ->
                if kind == "checkpoint", do: "activity", else: kind
              end)

            event =
              if event.kind == "message",
                do:
                  Map.merge(event, %{
                    role: if(event.id == "evt-001", do: "operator", else: "agent"),
                    text: event.summary
                  }),
                else: event

            children =
              for log <- logs, log.event_id == event.id do
                %{
                  id: log.id,
                  kind: "output",
                  time: log.time,
                  channel: log.channel,
                  text: log.text,
                  correlation_id: log.event_id
                }
              end

            [event | children]
          end)
          |> Enum.with_index(1)
          |> Enum.map(fn {event, seq} ->
            Map.merge(event, %{seq: seq, session_id: id, run_id: run_id, attempt_id: attempt_id})
          end)

        {:ok,
         %{
           session_id: id,
           run_id: run_id,
           attempt_id: attempt_id,
           cursor: length(events),
           events: events,
           session: session
         }}
    end
  end

  defp add_messages(events, session) do
    operator = %{
      id: "evt-001",
      kind: "message",
      title: "Operator supplied the task",
      summary: session.title,
      time: "13:42:01",
      status: "complete"
    }

    agent = %{
      id: "evt-004",
      kind: "message",
      title: "Agent reported the next step",
      summary: session.activity,
      time: "13:42:13",
      status: session.status
    }

    {before, after_events} = Enum.split_while(events, &(&1.id != "evt-005"))
    [operator | before] ++ [agent | after_events]
  end
end
