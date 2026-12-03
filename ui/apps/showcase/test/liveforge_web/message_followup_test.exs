defmodule Liveforge.MessageFollowupTest do
  use ExUnit.Case, async: false
  require Phoenix.LiveViewTest
  alias LiveforgeWeb.{ObservationLive, CatalogLive}

  defp socket do
    %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}},
      private: %{live_temp: %{}, lifecycle: %Phoenix.LiveView.Lifecycle{}}
    }
  end

  defp loaded, do: ObservationLive.load(socket(), "sf-142")

  defp params(s, rest),
    do:
      Map.merge(
        %{
          "context_token" => s.assigns.observe_context,
          "source_revision" => Integer.to_string(s.assigns.observe_followup.source_revision)
        },
        rest
      )

  defp prepare(s, id),
    do:
      ObservationLive.event(
        s,
        "observe_message_action",
        params(s, %{"action" => "prepare", "event_id" => id})
      )

  test "host resolves canonical visible messages and ignores supplied text or identity" do
    initial = loaded()

    {:noreply, draft} =
      ObservationLive.event(
        initial,
        "observe_message_action",
        params(initial, %{
          "action" => "prepare",
          "event_id" => "evt-004",
          "text" => "forged",
          "session_id" => "sf-144"
        })
      )

    assert draft.assigns.observe_followup.source.session_id == "sf-142"
    assert draft.assigns.observe_followup.prompt.text =~ "failure reproduces"
    refute draft.assigns.observe_followup.prompt.text =~ "forged"

    {:noreply, inspected} =
      ObservationLive.event(
        draft,
        "observe_message_action",
        params(draft, %{"action" => "inspect", "event_id" => "evt-004"})
      )

    assert inspected.assigns.observe_event.id == "evt-004"
    {:noreply, rejected} = prepare(initial, "evt-003")
    assert rejected.assigns.observe_followup.source == nil
  end

  test "future, inactive and previous-context message actions cannot prepare a draft" do
    initial = loaded()

    {:noreply, reset} =
      ObservationLive.event(initial, "observe_action", params(initial, %{"action" => "reset"}))

    {:noreply, hidden} = prepare(reset, "evt-004")
    assert hidden.assigns.observe_followup.source == nil
    next = ObservationLive.load(initial, "sf-144")

    {:noreply, stale} =
      ObservationLive.event(
        next,
        "observe_message_action",
        params(initial, %{"action" => "prepare", "event_id" => "evt-004"})
      )

    assert stale.assigns.observe_followup.source == nil
    {:ok, catalog} = CatalogLive.mount(%{}, %{}, socket())

    for {id, variant} <- [
          {"agent_card", "running"},
          {"message_actions", "unavailable"},
          {"message_actions", "empty"}
        ] do
      {:noreply, selected} =
        CatalogLive.handle_params(%{"id" => id, "variant" => variant}, "", catalog)

      {:noreply, unchanged} =
        CatalogLive.handle_event(
          "observe_message_action",
          params(selected, %{"action" => "prepare", "event_id" => "evt-004"}),
          selected
        )

      assert unchanged.assigns.observe_followup.source == nil
    end
  end

  test "replacement confirmation and submission route through shared native example handler" do
    {:noreply, draft} = prepare(loaded(), "evt-004")
    {:noreply, pending} = prepare(draft, "evt-001")
    assert pending.assigns.observe_followup.pending.id == "evt-001"

    {:noreply, replaced} =
      Liveforge.Stories.SessionObservation.handle_event(
        "observe_followup_decide",
        params(pending, %{"action" => "replace", "event_id" => "evt-001"}),
        pending
      )

    {:noreply, saved} =
      Liveforge.Stories.SessionObservation.handle_event(
        "observe_followup_submit",
        params(replaced, %{
          "text" => "<script>literal source</script>",
          "model" => "atlas",
          "web_search" => "false"
        }),
        replaced
      )

    assert [%{source: %{id: "evt-001"}}] = saved.assigns.observe_followup.receipts

    html =
      Phoenix.LiveViewTest.render_component(
        &ObservationLive.followup_panel/1,
        Map.take(saved.assigns, [:observe_followup, :observe_context])
      )

    assert html =~ "&lt;script&gt;literal source&lt;/script&gt;"
    refute html =~ "<script>literal"

    {:noreply, stale} =
      ObservationLive.event(
        saved,
        "observe_followup_change",
        params(replaced, %{"text" => "late text", "model" => "atlas"})
      )

    assert stale.assigns.observe_followup.prompt.text == ""
  end

  test "toolbars are sibling groups and source-bound composer fields carry host context" do
    conn = Plug.Test.conn(:get, "/sessions/sf-142/observe") |> LiveforgeWeb.Endpoint.call([])
    assert conn.status == 200
    assert conn.resp_body =~ "observe-message-actions-evt-004"
    assert conn.resp_body =~ ~s(role="group" aria-label="Message actions")

    for [_, body] <-
          Regex.scan(
            ~r/<button[^>]*class="observation-message"[^>]*>([\s\S]*?)<\/button>/,
            conn.resp_body
          ) do
      refute body =~ "<button"
    end

    {:noreply, draft} = prepare(loaded(), "evt-004")

    html =
      Phoenix.LiveViewTest.render_component(
        &ObservationLive.followup_panel/1,
        Map.take(draft.assigns, [:observe_followup, :observe_context])
      )

    assert html =~ ~s(name="context_token") and html =~ ~s(name="source_revision" value="1")
    assert html =~ "sf-142-attempt-1"
  end

  test "gallery copy, preparation and inspector share the one displayed canonical message" do
    {:ok, mounted} = CatalogLive.mount(%{}, %{}, socket())

    for variant <- ~w(default operator long) do
      {:noreply, selected} =
        CatalogLive.handle_params(%{"id" => "message_actions", "variant" => variant}, "", mounted)

      shown = Liveforge.MessageActions.fixture(variant).message
      hidden_id = if shown.id == "evt-004", do: "evt-001", else: "evt-004"

      {:noreply, hidden} =
        CatalogLive.handle_event(
          "observe_message_action",
          params(selected, %{"action" => "prepare", "event_id" => hidden_id}),
          selected
        )

      assert hidden.assigns.observe_followup.source == nil

      {:noreply, prepared} =
        CatalogLive.handle_event(
          "observe_message_action",
          params(selected, %{"action" => "prepare", "event_id" => shown.id}),
          selected
        )

      assert prepared.assigns.observe_followup.source.id == shown.id
      assert prepared.assigns.observe_followup.prompt.text =~ String.slice(shown.text, 0, 50)

      {:noreply, inspected} =
        CatalogLive.handle_event(
          "observe_message_action",
          params(prepared, %{"action" => "inspect", "event_id" => shown.id}),
          prepared
        )

      assert inspected.assigns.observe_event.id == shown.id
      html = Phoenix.LiveViewTest.render_component(&CatalogLive.render/1, inspected.assigns)
      assert html =~ "specimen-message-inspector"
    end
  end

  test "resetting the replay preserves the current draft while hidden turns stay unavailable" do
    {:noreply, draft} = prepare(loaded(), "evt-004")

    {:noreply, reset} =
      ObservationLive.event(draft, "observe_action", params(draft, %{"action" => "reset"}))

    assert reset.assigns.observe_cursor == 0
    assert reset.assigns.observe_followup == draft.assigns.observe_followup
    {:noreply, hidden} = prepare(reset, "evt-001")
    assert hidden.assigns.observe_followup == draft.assigns.observe_followup
  end
end
