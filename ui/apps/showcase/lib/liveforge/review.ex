defmodule Liveforge.Review do
  @moduledoc "Bounded, fixture-only source review and emitted trace data. No filesystem paths are opened."
  @before "def refresh(token) do\n  if token.expired do\n    {:error, :expired}\n  else\n    {:ok, token}\n  end\nend\n"
  @updated_source "def refresh(token) do\n  if token.expired do\n    refresh_session(token)\n  else\n    {:ok, token}\n  end\nend\n"
  def files(id) do
    if id == "sf-142" do
      [
        %{
          id: "token",
          path: "lib/auth/token.ex",
          language: "elixir",
          status: "modified",
          before: @before,
          after: @updated_source,
          binary: false
        },
        %{
          id: "test",
          path: "test/auth/token_refresh_test.exs",
          language: "elixir",
          status: "added",
          before: "",
          after:
            "test \"expired tokens refresh\" do\n  assert {:ok, fresh} = refresh(expired_token())\n  refute fresh.expired\nend\n",
          binary: false
        },
        %{
          id: "notes",
          path: "docs/token-refresh.md",
          language: "text",
          status: "deleted",
          before: "Expired tokens currently fail without a refresh attempt.\n",
          after: "",
          binary: false
        }
      ]
    else
      []
    end
  end

  def file(session_id, file_id), do: Enum.find(files(session_id), &(&1.id == file_id))

  def diff_rows(before, after_code) do
    old = split_file(before)
    new = split_file(after_code)

    if length(old) > 2000 or length(new) > 2000 do
      {:error, :too_large}
    else
      {rows, _, _} =
        Enum.reduce(List.myers_difference(old, new), {[], 1, 1}, fn {kind, lines}, acc ->
          Enum.reduce(lines, acc, fn text, {rows, left, right} ->
            row = %{
              kind: kind,
              text: text,
              old: if(kind == :ins, do: nil, else: left),
              new: if(kind == :del, do: nil, else: right)
            }

            {[row | rows], left + if(kind == :ins, do: 0, else: 1),
             right + if(kind == :del, do: 0, else: 1)}
          end)
        end)

      {:ok, Enum.reverse(rows)}
    end
  end

  defp split_file(""), do: []

  defp split_file(text),
    do:
      text
      |> String.replace("\r\n", "\n")
      |> String.split("\n", trim: false)
      |> then(fn lines ->
        if String.ends_with?(text, "\n"), do: Enum.drop(lines, -1), else: lines
      end)

  def traces(id) do
    case Liveforge.SessionBrowser.find(id) do
      nil ->
        []

      session ->
        events = Liveforge.SessionBrowser.events(id)

        [
          %{
            id: "span-#{id}",
            title: "Worker execution · #{session.issue}",
            status: session.status,
            description: "Emitted activity · fixture timing",
            duration_ms: 2400,
            children:
              Enum.with_index(events)
              |> Enum.map(fn {event, index} ->
                %{
                  id: "#{id}-#{event.id}",
                  event_id: event.id,
                  title: event.title,
                  status: event.status,
                  duration_ms: (index + 1) * 120,
                  description: event.summary,
                  detail: Map.get(event, :output, Map.get(event, :input, "")) |> payload(),
                  children: []
                }
              end)
          }
        ]
    end
  end

  defp payload(value) when is_binary(value), do: value
  defp payload(value), do: Jason.encode!(value, pretty: true)
end
