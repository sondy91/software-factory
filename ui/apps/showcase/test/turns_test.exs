defmodule Liveforge.TurnsTest do
  use ExUnit.Case, async: true
  alias Liveforge.Turns

  defp state, do: Turns.attributes("checkpoint", "default").state

  defp event(action, revision \\ 1, id \\ "checkpoint-1"),
    do: %{"action" => action, "id" => id, "expected_revision" => revision}

  test "restore requires review and exact current revision, and produces a one-shot receipt" do
    original = state()
    assert Turns.checkpoint_event(original, event("confirm")) == original
    reviewed = Turns.checkpoint_event(original, event("review"))
    assert reviewed.pending == %{id: "checkpoint-1", revision: 1}
    assert Turns.checkpoint_event(reviewed, event("confirm", 0)) == reviewed

    assert Turns.checkpoint_event(%{reviewed | revision: 2}, event("confirm")).turns ==
             original.turns

    restored = Turns.checkpoint_event(reviewed, event("confirm"))
    assert Enum.map(restored.turns, & &1.id) == ~w(turn-1 turn-2)
    assert restored.revision == 2
    assert restored.receipt =~ "Restored"
    assert Turns.checkpoint_event(restored, event("confirm")) == restored
    assert Turns.clear_receipt(restored).receipt == nil
  end

  test "read-only, disconnected, unknown, and malformed events cannot restore or select" do
    for flag <- [:readonly, :disconnected] do
      s = Map.put(state(), flag, true)
      assert Turns.checkpoint_event(s, event("review")) == s
      assert Turns.suggestion_event(s, %{"action" => "select", "id" => "suggestion-1"}) == s
    end

    s = state()
    assert Turns.checkpoint_event(s, event("review", 1, "unknown")) == s
    assert Turns.checkpoint_event(s, %{"action" => "confirm", "id" => []}) == s
    assert Turns.suggestion_event(s, %{"action" => "select", "id" => "unknown"}) == s
    disabled = Turns.attributes("suggestions", "disabled").state

    assert Turns.suggestion_event(disabled, %{"action" => "select", "id" => "suggestion-1"}) ==
             disabled

    assert Turns.suggestion_event(s, %{"action" => "select", "id" => "suggestion-1"}).selected_suggestion ==
             "Summarize the changes"
  end

  test "input is bounded and identifiers are strict, unique, and detached" do
    large = :binary.copy("x", 10000) <> "valid"
    part = binary_part(large, 10000, 5)

    entries =
      [
        %{id: part, text: String.duplicate("é", 600)},
        %{id: part, text: "duplicate"},
        %{id: String.duplicate("a", 81), text: "bad"},
        %{id: <<255>>, text: "bad"}
      ] ++ for n <- 1..60, do: %{id: "id-#{n}", text: "ok"}

    s = Turns.normalize(%{turns: entries})
    assert length(s.turns) <= 50
    assert Enum.count(s.turns, &(&1.id == "valid")) == 1
    assert hd(s.turns).text |> String.length() == 500
    assert :binary.referenced_byte_size(hd(s.turns).id) < byte_size(large)
    refute Enum.any?(s.turns, &(byte_size(&1.id) > 80))
  end
end
