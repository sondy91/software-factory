defmodule LiveforgeWeb.ObservationComponentsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias LiveforgeWeb.ObservationComponents, as: Observation

  defp message(attrs) do
    Map.merge(
      %{
        id: "event-1",
        seq: 1,
        role: "operator",
        text: "Hello",
        time: "09:42",
        session_id: "session-1",
        run_id: "run-1",
        attempt_id: "attempt-1"
      },
      attrs
    )
  end

  test "conversation escapes text and sends selection and context" do
    html =
      render_component(&Observation.session_conversation/1, %{
        id: "conversation",
        messages: [message(%{text: "<script>alert(1)</script>"})],
        selected_id: "event-1",
        context_token: "scope-1"
      })

    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
    assert html =~ ~s(phx-value-event-id="event-1")
    assert html =~ ~s(phx-value-context-token="scope-1")
    assert html =~ ~s(aria-pressed="true")
    assert html =~ "Operator"
  end

  test "normalization bounds, detaches and discards invalid or duplicate envelopes" do
    large = :binary.copy("x", 10_000) <> "event-1"
    id = binary_part(large, 10_000, 7)

    result =
      Observation.normalize_messages([
        message(%{id: id, text: String.duplicate("é", 5000), extra: "discard"}),
        message(%{id: id}),
        message(%{id: "bad id"}),
        message(%{role: "other"})
      ])

    assert [item] = result
    assert byte_size(item.text) == 8192
    assert String.valid?(item.text)
    assert :binary.referenced_byte_size(item.id) <= 64
    refute Map.has_key?(item, :extra)

    assert length(Observation.normalize_messages(for i <- 1..210, do: message(%{id: "e-#{i}"}))) ==
             200
  end

  test "empty state and replay controls reflect completion" do
    assert render_component(&Observation.session_conversation/1, %{id: "empty"}) =~
             "No conversation messages yet"

    html =
      render_component(&Observation.observation_summary/1, %{
        id: "summary",
        session_id: "s",
        run_id: "r",
        attempt_id: "a",
        visible_count: 2,
        total_count: 2,
        cursor: 2,
        context_token: "scope"
      })

    assert html =~ "Local fixture replay · no agent connected"
    assert html =~ ~s(phx-value-action="reset")
    assert html =~ ~s(phx-value-context-token="scope")
    assert length(Regex.scan(~r/disabled/, html)) == 2
  end
end
