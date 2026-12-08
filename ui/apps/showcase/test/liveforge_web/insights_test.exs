defmodule LiveforgeWeb.InsightsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.FactoryInsights
  alias LiveforgeWeb.InsightComponents

  test "fixtures render agent relationships and safe session links" do
    html =
      render_component(
        &InsightComponents.subagent_activity/1,
        Map.put(FactoryInsights.attributes("subagent_activity", "default"), :id, "agents")
      )

    assert html =~ "PARENT SESSION"
    assert html =~ "DELEGATED AGENTS"
    assert html =~ ~s(href="/sessions/sf-142")
    assert html =~ "Progress unknown"
  end

  test "agent data is bounded, escaped and rejects unsafe paths" do
    html =
      render_component(&InsightComponents.subagent_activity/1, %{
        id: "agents",
        agents: [%{name: "<script>", session_id: "../evil", status: "evil", progress: 101}]
      })

    assert html =~ "&lt;script&gt;"
    refute html =~ "href="
    assert html =~ "unknown"
    assert html =~ "Progress unknown"
    assert length(FactoryInsights.agents(List.duplicate(%{}, 100))) == 50

    assert FactoryInsights.agent(%{name: "a" <> String.duplicate("\u0301", 600)}).name ==
             "Unnamed agent"

    assert FactoryInsights.agent(%{name: <<255>>}).name == "Unnamed agent"
  end

  test "one token over capacity is reported despite rounded percentage" do
    html =
      render_component(&InsightComponents.context_metrics/1, %{
        id: "context",
        metrics: %{used: 128_001, capacity: 128_000}
      })

    assert html =~ "100% used"
    assert html =~ "Reported usage exceeds capacity"
    assert html =~ ~s(class="insight-limit")
  end

  test "context reports unknown, empty and over-limit without inventing prices" do
    for variant <- ~w(default unknown overlimit empty) do
      html =
        render_component(
          &InsightComponents.context_metrics/1,
          Map.put(FactoryInsights.attributes("context_metrics", variant), :id, "context")
        )

      assert html =~ "Context window"

      case variant do
        "unknown" -> assert html =~ "capacity unknown"
        "overlimit" -> assert html =~ "exceeds capacity" and html =~ "exceeds budget"
        "empty" -> assert html =~ "No context metrics"
        "default" -> assert html =~ "Caller-reported values"
      end
    end

    assert FactoryInsights.metrics(%{used: -1, capacity: 0, cost: -1, currency: "<bad>"}) == %{
             used: nil,
             capacity: nil,
             input: nil,
             output: nil,
             cached: nil,
             cost: nil,
             budget: nil,
             currency: nil
           }
  end
end
