defmodule Liveforge.SessionFeed do
  @moduledoc "Validates and bounds read-only session snapshots and projects their replay events."
  alias Liveforge.{FixtureSessionAdapter, SessionBrowser}

  @fields ~w(id session_id run_id attempt_id kind time title summary status input output stderr role text correlation_id channel)a
  @string_fields @fields -- [:input]
  @kinds ~w(message tool activity approval output)
  @max_events 200
  @max_string 4096

  def snapshot(session_id, adapter \\ FixtureSessionAdapter)

  def snapshot(session_id, adapter)
      when is_binary(session_id) and byte_size(session_id) <= 128 and is_atom(adapter) do
    case adapter.snapshot(session_id) do
      {:error, :not_found} -> {:error, :not_found}
      {:ok, raw} -> normalize(raw, session_id)
      _ -> {:error, :invalid_snapshot}
    end
  rescue
    _ -> {:error, :invalid_snapshot}
  end

  def snapshot(_, _), do: {:error, :invalid_snapshot}

  defp normalize(raw, requested) when is_map(raw) do
    with %{
           session_id: ^requested,
           run_id: run,
           attempt_id: attempt,
           cursor: cursor,
           events: events,
           session: session
         } <- raw,
         true <- valid_id?(requested) and valid_id?(run) and valid_id?(attempt),
         true <-
           is_list(events) and length(events) <= @max_events and is_integer(cursor) and
             cursor == length(events),
         %{id: ^requested} <- session,
         known when not is_nil(known) <- SessionBrowser.find(requested),
         {:ok, normalized} <- normalize_events(events, requested, run, attempt) do
      {:ok,
       %{
         session_id: copy(requested),
         run_id: copy(run),
         attempt_id: copy(attempt),
         cursor: cursor,
         events: normalized,
         session: known
       }}
    else
      _ -> {:error, :invalid_snapshot}
    end
  end

  defp normalize(_, _), do: {:error, :invalid_snapshot}

  defp normalize_events(events, session, run, attempt) do
    result =
      Enum.reduce_while(Enum.with_index(events, 1), {[], MapSet.new(), MapSet.new()}, fn {event,
                                                                                          seq},
                                                                                         {acc,
                                                                                          ids,
                                                                                          parents} ->
        with true <- is_map(event),
             %{
               id: id,
               seq: ^seq,
               session_id: ^session,
               run_id: ^run,
               attempt_id: ^attempt,
               kind: kind
             } <- event,
             true <- valid_id?(id) and kind in @kinds and not MapSet.member?(ids, id),
             true <- valid_fields?(event),
             true <- valid_kind?(event, parents) do
          clean =
            Map.new(@fields, fn key -> {key, clean_field(key, Map.get(event, key))} end)
            |> Map.merge(%{seq: seq, exit_code: Map.get(event, :exit_code)})

          new_parents = if kind == "output", do: parents, else: MapSet.put(parents, id)
          {:cont, {[clean | acc], MapSet.put(ids, id), new_parents}}
        else
          _ -> {:halt, :invalid}
        end
      end)

    case result do
      {list, _, _} -> {:ok, Enum.reverse(list)}
      _ -> {:error, :invalid_snapshot}
    end
  end

  defp valid_id?(value),
    do:
      is_binary(value) and byte_size(value) in 1..128 and String.valid?(value) and
        Regex.match?(~r/\A[a-zA-Z0-9_-]+\z/, value)

  defp valid_fields?(event) do
    (event.kind == "output" or
       Enum.all?([:time, :title, :summary, :status], &is_binary(Map.get(event, &1)))) and
      (is_nil(Map.get(event, :time)) or (is_binary(event.time) and byte_size(event.time) <= 128)) and
      Enum.all?(@string_fields, fn key ->
        value = Map.get(event, key)

        is_nil(value) or
          (is_binary(value) and byte_size(value) <= @max_string and String.valid?(value))
      end) and
      (is_nil(Map.get(event, :exit_code)) or
         (is_integer(event.exit_code) and event.exit_code in -255..255)) and
      valid_input?(Map.get(event, :input))
  end

  defp valid_input?(nil), do: true

  defp valid_input?(value) when is_binary(value),
    do: byte_size(value) <= @max_string and String.valid?(value)

  defp valid_input?(value) when is_map(value) do
    Enum.all?([:command, :cwd], fn key ->
      v = Map.get(value, key)
      is_nil(v) or (is_binary(v) and byte_size(v) <= @max_string and String.valid?(v))
    end)
  end

  defp valid_input?(_), do: false

  defp clean_field(:input, input) when is_map(input),
    do: input |> Map.take([:command, :cwd]) |> Map.new(fn {key, value} -> {key, copy(value)} end)

  defp clean_field(_, value), do: copy(value)
  defp copy(value) when is_binary(value), do: :binary.copy(value)
  defp copy(value), do: value

  defp valid_kind?(
         %{kind: "output", correlation_id: parent, channel: channel, text: text} = event,
         parents
       ),
       do:
         valid_id?(parent) and MapSet.member?(parents, parent) and channel in ~w(stdout stderr) and
           is_binary(text) and is_nil(Map.get(event, :role))

  defp valid_kind?(%{kind: "message", role: role, text: text} = event, _),
    do:
      role in ~w(operator agent) and is_binary(text) and is_nil(Map.get(event, :correlation_id)) and
        is_nil(Map.get(event, :channel))

  defp valid_kind?(event, _),
    do:
      is_nil(Map.get(event, :correlation_id)) and is_nil(Map.get(event, :channel)) and
        is_nil(Map.get(event, :role))

  def read_after(%{cursor: max, events: events}, cursor, limit)
      when is_integer(max) and is_list(events) and is_integer(cursor) and cursor >= 0 and
             cursor <= max and is_integer(limit) and limit in 1..50 do
    {:ok, events |> Enum.drop(cursor) |> Enum.take(limit)}
  end

  def read_after(_, _, _), do: {:error, :invalid_cursor}

  def visible(%{events: events, cursor: max}, cursor)
      when is_integer(cursor) and cursor >= 0 and cursor <= max,
      do: Enum.take(events, cursor)

  def visible(_, _), do: []

  def project(events) when is_list(events) do
    %{
      timeline:
        events
        |> Enum.reject(&(&1.kind == "output"))
        |> Enum.map(fn event -> Map.reject(event, fn {_, value} -> is_nil(value) end) end),
      output:
        for(
          %{kind: "output"} = event <- events,
          do: %{
            id: event.id,
            time: event.time,
            channel: event.channel,
            text: event.text,
            event_id: event.correlation_id
          }
        ),
      messages: Enum.filter(events, &(&1.kind == "message"))
    }
  end
end
