defmodule Liveforge.ResponseTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  alias Liveforge.{ResponseDemo, ResponseState}
  alias LiveforgeWeb.ResponseComponents

  defp event(state, seq, text),
    do: %{epoch: state.epoch, run_id: state.run_id, seq: seq, text: text}

  test "accepts ordered fragments, ignores duplicates, rejects gaps and old runs" do
    {:ok, state} = ResponseState.new(1, "run-1") |> ResponseState.start()
    {:ok, state} = ResponseState.append(state, event(state, 1, "hello"))
    assert {:ok, ^state} = ResponseState.append(state, event(state, 1, "replacement"))
    assert {:error, :gap} = ResponseState.append(state, event(state, 3, "gap"))
    assert {:error, :stale} = ResponseState.append(state, %{event(state, 2, "old") | epoch: 0})

    assert {:error, :stale} =
             ResponseState.append(state, %{event(state, 2, "old") | run_id: "other"})

    assert state.text == "hello"
  end

  test "bounds input bytes and retained chunks and validates UTF-8" do
    {:ok, state} = ResponseState.new() |> ResponseState.start()

    assert {:error, :fragment} =
             ResponseState.append(state, event(state, 1, :binary.copy("a", 2049)))

    assert {:error, :fragment} = ResponseState.append(state, event(state, 1, <<255>>))

    full =
      Enum.reduce(1..64, state, fn seq, acc ->
        {:ok, next} = ResponseState.append(acc, event(acc, seq, "x"))
        next
      end)

    assert {:error, :limit} = ResponseState.append(full, event(full, 65, "x"))

    full_bytes =
      Enum.reduce(1..8, state, fn seq, acc ->
        {:ok, next} = ResponseState.append(acc, event(acc, seq, :binary.copy("x", 2048)))
        next
      end)

    assert {:error, :limit} = ResponseState.append(full_bytes, event(full_bytes, 9, "x"))
  end

  test "copies bounded IDs and text out of larger binaries" do
    source = :binary.copy("a", 10_000)
    id = binary_part(source, 0, 100)
    text = binary_part(source, 100, 100)
    {:ok, state} = ResponseState.new(0, id) |> ResponseState.start()
    {:ok, state} = ResponseState.append(state, event(state, 1, text))
    assert :binary.referenced_byte_size(state.run_id) == byte_size(state.run_id)
    assert :binary.referenced_byte_size(hd(state.chunks).text) == 100
  end

  test "publishes invalidations for snapshots" do
    Phoenix.PubSub.subscribe(Liveforge.PubSub, ResponseDemo.topic())
    {:ok, pid} = start_supervised({ResponseDemo, name: nil, auto: false})
    assert {:ok, _} = ResponseDemo.act("start", pid)
    assert_receive {:response_updated, 0, 0}
    ResponseDemo.tick(pid)
    assert_receive {:response_updated, 0, 1}
    assert %{cursor: 1} = ResponseDemo.snapshot(pid)
  end

  test "terminal and paused states preserve text and reject new fragments" do
    {:ok, state} = ResponseState.new() |> ResponseState.start()
    {:ok, state} = ResponseState.append(state, event(state, 1, "partial"))

    for transition <- [
          &ResponseState.pause/1,
          &ResponseState.complete/1,
          &ResponseState.cancel/1,
          &ResponseState.fail/1
        ] do
      {:ok, stopped} = transition.(state)
      assert stopped.text == "partial"
      assert {:error, :unavailable} = ResponseState.append(stopped, event(stopped, 2, "new"))
    end
  end

  test "simulator invalidates stale ticks and retains a recovery snapshot" do
    {:ok, pid} = start_supervised({ResponseDemo, name: nil, auto: false})
    assert {:ok, running} = ResponseDemo.act("start", pid)
    old_token = :sys.get_state(pid).token
    first = ResponseDemo.tick(pid)
    assert first.cursor == 1
    assert {:ok, paused} = ResponseDemo.act("pause", pid)
    send(pid, {:tick, running.epoch, old_token})
    assert ResponseDemo.snapshot(pid) == paused
    assert {:ok, resumed} = ResponseDemo.act("resume", pid)
    resumed_token = :sys.get_state(pid).token
    assert {:ok, reset} = ResponseDemo.act("reset", pid)
    send(pid, {:tick, resumed.epoch, resumed_token})
    assert ResponseDemo.snapshot(pid) == reset
    assert reset.epoch == 1 and reset.cursor == 0 and reset.text == ""
    assert {:error, :invalid_action, ^reset} = ResponseDemo.act("unknown", pid)
    assert {:ok, _} = ResponseDemo.act("start", pid)
    Enum.each(1..4, fn _ -> ResponseDemo.tick(pid) end)
    assert %{status: "complete", cursor: 4} = ResponseDemo.snapshot(pid)
  end

  test "component escapes response text and shows plain text state" do
    {:ok, state} = ResponseState.new() |> ResponseState.start()
    {:ok, state} = ResponseState.append(state, event(state, 1, "<script>alert(1)</script>"))

    html =
      render_component(&ResponseComponents.streaming_response/1,
        id: "response-test",
        state: state
      )

    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
    assert html =~ "Sequence 1"
    assert html =~ "Pause"
  end
end
