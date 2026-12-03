defmodule Liveforge.FollowupDraftTest do
  use ExUnit.Case, async: true
  alias Liveforge.{FollowupDraft, MessageActions}
  defp message(kind \\ "default"), do: MessageActions.fixture(kind).message

  test "prepare resolves bounded canonical text and preserves existing drafts until confirmation" do
    initial = FollowupDraft.initial()
    draft = FollowupDraft.prepare(initial, message(), "0")
    assert draft.source.id == "evt-004"
    assert draft.source.attempt_id == "sf-142-attempt-1"
    assert draft.prompt.text =~ "Follow up on evt-004"
    assert draft.source_revision == 1
    pending = FollowupDraft.prepare(draft, message("operator"), "1")
    assert pending.prompt == draft.prompt
    assert pending.source == draft.source
    assert pending.pending.id == "evt-001"

    keep =
      FollowupDraft.decide(pending, %{
        "action" => "keep",
        "event_id" => "evt-001",
        "source_revision" => "2"
      })

    assert keep.pending == nil and keep.prompt == draft.prompt

    replace =
      FollowupDraft.decide(pending, %{
        "action" => "replace",
        "event_id" => "evt-001",
        "source_revision" => "2"
      })

    assert replace.source.id == "evt-001" and replace.source_revision == 3
    assert replace.prompt.text =~ "Follow up on evt-001"

    assert FollowupDraft.decide(replace, %{
             "action" => "replace",
             "event_id" => "evt-001",
             "source_revision" => "1"
           }) == replace
  end

  test "revision and policy guards reject stale form and replacement events" do
    draft = FollowupDraft.prepare(FollowupDraft.initial(), message(), "0")
    assert FollowupDraft.prepare(draft, message("operator"), "0") == draft

    assert FollowupDraft.form(draft, "update", %{
             "text" => "stale",
             "model" => "atlas",
             "source_revision" => "0"
           }) == draft

    pending = FollowupDraft.prepare(draft, message("operator"), "1")

    assert FollowupDraft.decide(pending, %{
             "action" => "replace",
             "event_id" => "forged",
             "source_revision" => "1"
           }) == pending

    for prompt <- [%{draft.prompt | read_only: true}, %{draft.prompt | connected: false}] do
      state = %{draft | prompt: prompt}
      assert FollowupDraft.prepare(state, message("operator"), "1") == state
    end
  end

  test "local submission retains source identity, bounded receipts and invalidates old form version" do
    draft = FollowupDraft.prepare(FollowupDraft.initial(), message(), "0")

    params = %{
      "text" => "Keep the regression scoped.",
      "model" => "atlas",
      "web_search" => "false",
      "source_revision" => "1"
    }

    saved = FollowupDraft.form(draft, "submit", params)

    assert [
             %{
               source: %{id: "evt-004", attempt_id: "sf-142-attempt-1"},
               text: "Keep the regression scoped."
             }
           ] = saved.receipts

    assert saved.prompt.text == "" and saved.prompt.receipts == []
    assert saved.source_revision == 2
    assert FollowupDraft.form(saved, "submit", params) == saved

    state =
      Enum.reduce(1..10, saved, fn _, acc ->
        FollowupDraft.form(
          acc,
          "submit",
          Map.put(params, "source_revision", Integer.to_string(acc.source_revision))
        )
      end)

    assert length(state.receipts) == 5
    assert state.notice =~ "No instruction was sent"
  end

  test "long context is a small valid preview and invalid actions never invent a source" do
    draft = FollowupDraft.prepare(FollowupDraft.initial(), message("long"), "0")
    assert String.length(draft.prompt.text) < 1100
    assert draft.prompt.error == nil
    empty = FollowupDraft.initial()
    assert FollowupDraft.prepare(empty, nil, "0") == empty
    assert FollowupDraft.form(empty, "submit", %{"source_revision" => "0"}) == empty
  end

  test "a long combining-mark grapheme still produces a byte-bounded valid draft" do
    raw = %{message() | text: "x" <> String.duplicate("\u0301", 4000)}
    draft = FollowupDraft.prepare(FollowupDraft.initial(), raw, "0")
    assert draft.prompt.error == nil
    assert byte_size(draft.prompt.text) < 3200
    assert String.valid?(draft.prompt.text)
    assert draft.source.id == raw.id
  end

  test "old replacement consent cannot apply after keep and re-proposing the same message" do
    draft = FollowupDraft.prepare(FollowupDraft.initial(), message(), "0")
    first = FollowupDraft.prepare(draft, message("operator"), "1")

    old = %{
      "action" => "replace",
      "event_id" => "evt-001",
      "source_revision" => Integer.to_string(first.source_revision)
    }

    kept = FollowupDraft.decide(first, Map.put(old, "action", "keep"))

    second =
      FollowupDraft.prepare(kept, message("operator"), Integer.to_string(kept.source_revision))

    assert second.pending.id == "evt-001"
    assert FollowupDraft.decide(second, old) == second
    refute second.source_revision == first.source_revision
  end
end
