defmodule Liveforge.WorkspaceTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Workspace
  alias LiveforgeWeb.WorkspaceComponents

  test "only valid two-pane percentages are recorded" do
    state = Workspace.initial_state()
    assert Workspace.record_resize(state, %{"sizes" => [20, 80]}).sizes == [20, 80]
    assert Workspace.record_resize(state, %{"sizes" => [50.01, 49.99]}).receipt
    for invalid <- [[19, 81], [80, 21], [50], [50, 50, 0], ["50", 50], nil, %{}] do
      assert Workspace.record_resize(state, %{"sizes" => invalid}) == state
    end
    assert Workspace.record_resize(state, %{}) == state
  end

  test "renders named direct Petal children with bounded safe attributes" do
    html = render_component(&WorkspaceComponents.resizable_workspace/1, id: "sample", receipt: "<done>")
    assert html =~ ~s(id="sample-group")
    assert html =~ ~s(phx-hook="PetalResizable")
    assert html =~ ~s(aria-controls="sample-code")
    assert html =~ ~s(aria-valuemin="20")
    assert html =~ ~s(aria-valuemax="80")
    assert html =~ "&lt;done&gt;"
    assert html =~ "Reset layout"
    assert html =~ "Sample trace"
    assert Workspace.id(:binary.copy("x", 81)) == "workspace"
    assert Workspace.text(<<255>>, nil) == nil
    assert Workspace.event("bad event", "fallback") == "fallback"
    assert Workspace.context_token("generation-1") == "generation-1"
    assert Workspace.context_token("invalid token") == nil
    assert Workspace.context_token(:binary.copy("x", 81)) == nil
    html = render_component(&WorkspaceComponents.resizable_workspace/1, id: "token", context_token: "generation-1")
    assert html =~ ~s(data-context-token="generation-1")
  end

  test "vertical and empty fixtures have clear semantics" do
    html = render_component(&WorkspaceComponents.resizable_workspace/1, Workspace.fixture("vertical"))
    assert html =~ ~s(data-orientation="vertical")
    assert html =~ ~s(aria-orientation="horizontal")
    html = render_component(&WorkspaceComponents.resizable_workspace/1, Workspace.fixture("empty"))
    assert html =~ "No run output yet."
    refute html =~ "Build started"
  end
end
