defmodule Liveforge.ControlTest do
  use ExUnit.Case, async: false
  alias Liveforge.{SessionControlState, SessionControlStore, SessionBrowser}
  alias LiveforgeWeb.{SessionLive, ControlComponents, CatalogLive}

  setup do
    SessionControlStore.reset()
    on_exit(fn -> SessionControlStore.reset() end)
    :ok
  end

  defp params(state, action, extra \\ %{}),
    do:
      Map.merge(
        %{
          "session_id" => state.session_id,
          "revision" => state.revision,
          "action" => action,
          "request_id" => if(state.permission, do: state.permission.id, else: nil)
        },
        extra
      )

  defp session_socket(id) do
    {:ok, socket} =
      SessionLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}}})

    {:noreply, socket} = SessionLive.handle_params(%{"id" => id}, "", socket)
    socket
  end

  test "cancel and retry are state checked, revisioned, and create a fresh attempt" do
    state = SessionControlState.fixture("running")
    assert {:error, :unavailable} = SessionControlState.transition(state, params(state, "retry"))
    {:ok, cancelled} = SessionControlState.transition(state, params(state, "cancel"))
    assert cancelled.status == "cancelled"
    assert cancelled.revision == 1
    assert {:error, :stale} = SessionControlState.transition(cancelled, params(state, "cancel"))
    {:ok, retried} = SessionControlState.transition(cancelled, params(cancelled, "retry"))
    assert retried.status == "running"
    assert retried.attempt == 2
    assert Enum.map(retried.history, & &1.action) == ["cancel", "retry"]
  end

  test "permission decisions bind to one request and retries require a fresh permission" do
    state = SessionControlState.fixture("awaiting")

    assert {:error, :request} =
             SessionControlState.transition(
               state,
               params(state, "allow", %{"request_id" => "old-request"})
             )

    {:ok, denied} = SessionControlState.transition(state, params(state, "deny"))
    assert denied.status == "failed"
    assert denied.permission.status == "denied"

    assert {:error, :unavailable} =
             SessionControlState.transition(denied, params(denied, "allow"))

    {:ok, retried} = SessionControlState.transition(denied, params(denied, "retry"))
    assert retried.status == "awaiting"
    assert retried.permission.id != state.permission.id
    assert retried.permission.scope == state.permission.scope
    {:ok, approved} = SessionControlState.transition(retried, params(retried, "allow"))
    assert approved.status == "running"
    assert approved.permission.status == "approved"

    assert {:error, :unavailable} =
             SessionControlState.transition(approved, params(approved, "allow"))
  end

  test "instructions are trimmed, byte and character bounded, and histories retain at most twenty" do
    state = SessionControlState.fixture("running")

    for instruction <- [
          " ",
          nil,
          %{},
          String.duplicate("x", 501),
          String.duplicate("a\u0301", 3000)
        ] do
      assert {:error, :instruction} =
               SessionControlState.transition(
                 state,
                 params(state, "instruction", %{"instruction" => instruction})
               )
    end

    final =
      Enum.reduce(1..25, state, fn n, current ->
        {:ok, next} =
          SessionControlState.transition(
            current,
            params(current, "instruction", %{"instruction" => "  scoped instruction #{n}  "})
          )

        next
      end)

    assert final.revision == 25
    assert length(final.instructions) == 20
    assert length(final.history) == 20
    assert List.last(final.instructions).text == "scoped instruction 25"
  end

  test "read-only, disconnected, completed, wrong-session and malformed requests are rejected server-side" do
    for variant <- ~w(read_only disconnected complete) do
      state = SessionControlState.fixture(variant)

      for action <- ~w(cancel retry instruction allow deny) do
        assert {:error, _} = SessionControlState.transition(state, params(state, action))
        refute SessionControlState.allowed?(state, action)
      end
    end

    state = SessionControlState.fixture("running")

    assert {:error, :wrong_session} =
             SessionControlState.transition(
               state,
               params(state, "cancel", %{"session_id" => "sf-145"})
             )

    for value <- [-1, "0junk", %{}, nil] do
      assert {:error, :stale} =
               SessionControlState.transition(
                 state,
                 params(state, "cancel", %{"revision" => value})
               )
    end

    assert {:ok, _} =
             SessionControlState.transition(state, params(state, "cancel", %{"revision" => "0"}))
  end

  test "the shared store serializes concurrent decisions and broadcasts only accepted transitions" do
    Phoenix.PubSub.subscribe(Liveforge.PubSub, SessionControlStore.topic())
    state = SessionControlStore.snapshot("sf-143")

    tasks =
      for action <- ~w(allow deny),
          do:
            Task.async(fn -> SessionControlStore.act(state.session_id, params(state, action)) end)

    results = Enum.map(tasks, &Task.await/1)
    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &match?({:error, :stale, _}, &1)) == 1
    assert_receive {:session_control, "sf-143", %{revision: 1}}
    refute_receive {:session_control, "sf-143", _}, 20
    assert length(SessionControlStore.snapshot("sf-143").history) == 1
    assert {:error, :not_found, nil} = SessionControlStore.act("unknown", %{})
    assert length(SessionControlStore.sessions()) == 4
  end

  test "remount recovers state, stale PubSub payloads cannot roll back, and output stays historical" do
    original_output = SessionBrowser.output("sf-142")
    socket = session_socket("sf-142")

    {:noreply, cancelled} =
      SessionLive.handle_event(
        "session_control",
        params(socket.assigns.control_state, "cancel"),
        socket
      )

    assert cancelled.assigns.session.status == "cancelled"
    fresh = session_socket("sf-142")
    assert fresh.assigns.control_state.status == "cancelled"

    {:noreply, retried} =
      SessionLive.handle_event(
        "session_control",
        params(fresh.assigns.control_state, "retry"),
        fresh
      )

    {:noreply, synced} =
      SessionLive.handle_info({:session_control, "sf-142", socket.assigns.control_state}, retried)

    assert synced.assigns.control_state.attempt == 2
    assert synced.assigns.control_state.status == "running"
    assert SessionBrowser.output("sf-142") == original_output
    assert Enum.find(synced.assigns.sessions, &(&1.id == "sf-142")).status == "running"
  end

  test "isolated catalog controls do not mutate the store and accepted instructions get targeted acknowledgements" do
    initial = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        selected: Liveforge.Catalog.find("intervention_controls"),
        control_state: SessionControlState.fixture("running"),
        control_feedback: ""
      }
    }

    event =
      params(initial.assigns.control_state, "instruction", %{
        "instruction" => "inspect the guard",
        "form_id" => "specimen-controls-instruction-form"
      })

    {:noreply, updated} = CatalogLive.handle_event("session_control", event, initial)
    assert updated.assigns.control_state.revision == 1
    assert SessionControlStore.snapshot("sf-142").revision == 0

    {:noreply, example} =
      Liveforge.Stories.SessionInterventions.handle_event("session_control", event, initial)

    assert example.assigns.control_state.instructions ==
             updated.assigns.control_state.instructions

    assert ["controls:instruction_ack", %{id: "specimen-controls-instruction-form"}] in Phoenix.LiveView.Utils.get_push_events(
             updated
           )

    {:noreply, rejected} = ControlComponents.local_event(initial, %{event | "instruction" => " "})
    assert rejected.assigns.control_feedback =~ "1 and 500"
    assert Phoenix.LiveView.Utils.get_push_events(rejected) == []
  end

  test "rendering escapes instruction receipts and exposes the bound request scope and empty state" do
    import Phoenix.Component
    import LiveforgeWeb.ControlComponents
    state = SessionControlState.fixture("awaiting")

    {:ok, state} =
      SessionControlState.transition(
        state,
        params(state, "instruction", %{"instruction" => "<script>example</script>"})
      )

    assigns = %{__changed__: %{}, state: state}

    html =
      Phoenix.HTML.Safe.to_iodata(~H"""
      <.session_controls id="controls-escape" state={@state}/>
      """)
      |> IO.iodata_to_binary()

    assert html =~ "&lt;script&gt;example&lt;/script&gt;"
    refute html =~ "<script>example</script>"
    assert html =~ "github.create_pull_request"
    assert html =~ state.permission.id
    assert html =~ "InstructionForm"
    assert html =~ "phx-hook=\"PetalAlertDialog\""

    story =
      Plug.Test.conn(:get, "/storybook/examples/session_interventions")
      |> LiveforgeWeb.Endpoint.call([])

    assert story.status == 200
    assert story.resp_body =~ "Starting session state"

    assert Plug.Test.conn(:get, "/gallery/intervention_controls?variant=empty")
           |> LiveforgeWeb.Endpoint.call([])
           |> Map.fetch!(:resp_body) =~ "Choose a session"
  end
end
