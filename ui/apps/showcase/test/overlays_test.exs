defmodule Liveforge.OverlaysTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Overlays
  alias LiveforgeWeb.OverlayComponents

  defp state, do: Overlays.attributes("overlay_primitives", "default").state

  defp params(s, action),
    do: %{
      "session_id" => "sf-142",
      "expected_revision" => Integer.to_string(s.revision),
      "action" => action
    }

  test "pin and typed preference create local receipts with revision checks" do
    s = state()
    pinned = Overlays.event(s, params(s, "pin"))
    assert pinned.pinned and pinned.receipt == "Session pinned locally."
    assert pinned.revision == 1
    assert Overlays.event(pinned, params(s, "pin")) == pinned
    unpinned = Overlays.event(pinned, params(pinned, "pin"))
    refute unpinned.pinned

    updated =
      Overlays.event(unpinned, Map.put(params(unpinned, "preference"), "preference", "on"))

    assert updated.preference and updated.receipt == "Preference saved locally."
    off = Overlays.event(updated, Map.put(params(updated, "preference"), "preference", "off"))
    refute off.preference
    assert Overlays.event(s, Map.put(params(s, "preference"), "preference", true)) == s
    assert Overlays.event(s, params(s, "cancel")) == s
    assert Overlays.event(s, Map.put(params(s, "pin"), "session_id", "other")) == s
  end

  test "instance token rejects delayed and missing event tokens after revision reset" do
    previous = %{state() | context_token: "instance-old"}
    current = %{state() | context_token: "instance-new"}
    old_event = Map.put(params(previous, "pin"), "context_token", previous.context_token)
    assert Overlays.event(current, old_event) == current
    assert Overlays.event(current, params(current, "pin")) == current
    valid = Map.put(params(current, "pin"), "context_token", current.context_token)
    assert Overlays.event(current, valid).pinned

    preference =
      params(current, "preference")
      |> Map.put("context_token", "instance-old")
      |> Map.put("preference", "on")

    assert Overlays.event(current, preference) == current

    html =
      render_component(&OverlayComponents.overlay_primitives/1,
        id: "token-example",
        state: current
      )

    assert html =~ ~s(name="context_token" value="instance-new")
    assert html =~ "instance-new"
  end

  test "readonly, disconnected and empty states reject changes" do
    for flag <- [:readonly, :disconnected, :empty] do
      s = state() |> Map.put(flag, true)
      assert Overlays.event(s, params(s, "pin")) == s
      assert Overlays.event(s, Map.put(params(s, "preference"), "preference", "on")) == s
    end
  end

  test "rendered panel has an accessible name, fixed links, disabled action and safe id" do
    html =
      render_component(&OverlayComponents.overlay_primitives/1,
        id: "overlay-test",
        state: state()
      )

    assert html =~ ~s(role="dialog")
    assert html =~ ~s(aria-labelledby="overlay-test-panel-title")
    assert html =~ ~s(phx-hook="PetalPopover")
    assert html =~ ~s(phx-hook="PetalContextMenu")
    assert html =~ ~s(href="/sessions/sf-142")
    assert html =~ ~s(href="/gallery/artifact_browser")
    assert html =~ "Cancel run unavailable"
    assert html =~ "disabled"

    bad =
      render_component(&OverlayComponents.overlay_primitives/1,
        id: "bad\" id=\"attack",
        state: state()
      )

    assert bad =~ ~s(id="overlay-demo")
    refute bad =~ ~s(id="attack")
  end

  test "read-only and empty views do not expose mutable controls" do
    readonly =
      render_component(&OverlayComponents.overlay_primitives/1,
        id: "readonly",
        state: %{state() | readonly: true}
      )

    refute readonly =~ ~s(phx-hook="PetalContextMenu")
    assert readonly =~ "disabled"

    empty =
      render_component(&OverlayComponents.overlay_primitives/1,
        id: "empty",
        state: %{state() | empty: true}
      )

    assert empty =~ "No session available"
    refute empty =~ "popovertarget"
  end
end
