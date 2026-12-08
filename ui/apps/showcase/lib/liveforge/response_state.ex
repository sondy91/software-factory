defmodule Liveforge.ResponseState do
  @moduledoc "Pure bounded plain-text response accumulator. Sequence numbers start at one."
  @max_chunks 64
  @max_bytes 16_384
  @max_fragment_bytes 2_048
  @max_id_bytes 128
  def limits, do: %{chunks: @max_chunks, bytes: @max_bytes, fragment_bytes: @max_fragment_bytes}

  def new(epoch \\ 0, run_id \\ "demo-0")
      when is_integer(epoch) and epoch >= 0 and is_binary(run_id) and byte_size(run_id) > 0 and
             byte_size(run_id) <= @max_id_bytes do
    if String.valid?(run_id) do
      %{
        epoch: epoch,
        run_id: :binary.copy(run_id),
        status: "idle",
        cursor: 0,
        chunks: [],
        bytes: 0,
        text: ""
      }
    else
      raise ArgumentError, "invalid run ID"
    end
  end

  def start(%{status: "idle"} = state), do: {:ok, %{state | status: "running"}}
  def start(_), do: {:error, :unavailable}
  def pause(%{status: "running"} = state), do: {:ok, %{state | status: "paused"}}
  def pause(_), do: {:error, :unavailable}
  def resume(%{status: "paused"} = state), do: {:ok, %{state | status: "running"}}
  def resume(_), do: {:error, :unavailable}
  def complete(%{status: "running"} = state), do: {:ok, %{state | status: "complete"}}
  def complete(_), do: {:error, :unavailable}

  def cancel(%{status: status} = state) when status in ~w(running paused),
    do: {:ok, %{state | status: "cancelled"}}

  def cancel(_), do: {:error, :unavailable}

  def fail(%{status: status} = state) when status in ~w(running paused),
    do: {:ok, %{state | status: "failed"}}

  def fail(_), do: {:error, :unavailable}

  @doc "Append the next fragment, ignoring duplicate sequence numbers and rejecting stale or out-of-order events."
  def append(state, %{epoch: epoch, run_id: run_id, seq: seq, text: text}) do
    cond do
      epoch != state.epoch or run_id != state.run_id ->
        {:error, :stale}

      !is_integer(seq) or seq < 1 ->
        {:error, :sequence}

      seq <= state.cursor ->
        {:ok, state}

      seq != state.cursor + 1 ->
        {:error, :gap}

      state.status != "running" ->
        {:error, :unavailable}

      !is_binary(text) or byte_size(text) == 0 or byte_size(text) > @max_fragment_bytes ->
        {:error, :fragment}

      !String.valid?(text) ->
        {:error, :fragment}

      length(state.chunks) >= @max_chunks or state.bytes + byte_size(text) > @max_bytes ->
        {:error, :limit}

      true ->
        copy = :binary.copy(text)
        chunks = state.chunks ++ [%{seq: seq, text: copy}]

        {:ok,
         %{
           state
           | cursor: seq,
             chunks: chunks,
             bytes: state.bytes + byte_size(copy),
             text: IO.iodata_to_binary(Enum.map(chunks, & &1.text))
         }}
    end
  end

  def append(_, _), do: {:error, :invalid}

  def fixture("streaming_response", variant) do
    state = new(1, "fixture-1")

    state =
      if variant in ~w(running complete failed), do: elem(start(state), 1), else: state

    state =
      if variant in ~w(running complete failed),
        do:
          elem(
            append(state, %{
              epoch: 1,
              run_id: "fixture-1",
              seq: 1,
              text: "I checked the refresh flow and found the expiry boundary.\n"
            }),
            1
          ),
        else: state

    state =
      case variant do
        "complete" -> elem(complete(state), 1)
        "failed" -> elem(fail(state), 1)
        _ -> state
      end

    %{state: state}
  end
end
