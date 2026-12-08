defmodule Liveforge.MessageActionsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.MessageActions
  alias LiveforgeWeb.MessageActionComponents

  test "normalizes an allowlist and bounds UTF-8 text" do
    message = MessageActions.fixture("default").message
    clean = MessageActions.normalize(Map.put(message, :secret, "discard"))

    assert Map.keys(clean) |> Enum.sort() ==
             Enum.sort(~w(id session_id run_id attempt_id role text time)a)

    assert clean.id == "evt-004"

    assert MessageActions.normalize(%{message | text: String.duplicate("é", 5000)}).text ==
             String.duplicate("é", 4096)

    assert MessageActions.normalize(%{message | text: String.duplicate("x", 8191) <> "é"}).text ==
             String.duplicate("x", 8191)

    assert MessageActions.normalize(%{message | text: <<255>>}) == nil
    assert MessageActions.normalize(%{message | id: "bad id"}) == nil
    assert MessageActions.normalize(%{message | id: <<255>>}) == nil
    assert MessageActions.normalize(%{message | role: "other"}) == nil
    assert MessageActions.normalize(%{message | time: String.duplicate("x", 129)}) == nil
    assert MessageActions.normalize(nil) == nil
  end

  test "renders separate local copy and host action controls" do
    attrs = MessageActions.fixture("default")
    html = render_component(&MessageActionComponents.message_actions/1, attrs)
    assert html =~ "data-copy-message"
    assert html =~ "data-message-source"
    assert html =~ "prepare"
    assert html =~ "evt-004"
    assert html =~ "aria-live=\"polite\""

    assert render_component(
             &MessageActionComponents.message_actions/1,
             MessageActions.fixture("empty")
           ) =~ "No message selected"

    unavailable =
      render_component(
        &MessageActionComponents.message_actions/1,
        MessageActions.fixture("unavailable")
      )

    refute unavailable =~ "data-copy-message"
    assert unavailable =~ "unavailable"
    assert MessageActions.fixture("operator").message.id == "evt-001"
  end
end
