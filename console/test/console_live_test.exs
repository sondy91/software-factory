defmodule FactoryConsole.ConsoleLiveTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  @endpoint FactoryConsole.Endpoint

  defp get(path) do
    conn = Phoenix.ConnTest.build_conn() |> Phoenix.ConnTest.get(path)
    conn.resp_body
  end

  test "fixture inbox shows needs-attention labels, reasons, and ages without evidence detail" do
    html = get("/")

    assert html =~ "Needs attention"
    assert html =~ "Needs decision"
    assert html =~ "Needs reconciliation"
    assert html =~ "Ready for PR review"
    assert html =~ "Pending operator decision"
    assert html =~ "Tests passed, CI passed, draft PR #42"
    refute html =~ "Proposed remedy"
  end

  test "detail shows stage, freshness, evidence, links, and disabled decision controls" do
    html = get("/runs/fixture-4")

    assert html =~ "Last known stage"
    assert html =~ "Ready for PR review"
    assert html =~ "Evidence from this observation only"
    assert html =~ "Tests: passed"
    assert html =~ "CI: passed"
    assert html =~ "example.invalid/pull/42"
    assert html =~ "Non-operational in this read-only phase"
    assert html =~ ~s(<button type="button" disabled>Approve</button>)
    assert html =~ ~s(<button type="button" disabled>Deny</button>)
    refute html =~ "phx-submit"
    refute html =~ "SECRET"
  end

  test "blocked detail shows worker problem and remedy as text only" do
    html = get("/runs/fixture-2")

    assert html =~ "Worker problem"
    assert html =~ "The synthetic prerequisite is missing."
    assert html =~ "Proposed remedy (not an approval)"
    assert html =~ "Review the prerequisite before dispatch."
  end

  test "stale and unavailable fixtures are labelled, not presented as live" do
    html = get("/runs/fixture-7")
    assert html =~ "Stale"
    assert html =~ "last observed 1 hour ago"
    assert html =~ "Last known stage"
    assert html =~ "running"

    html = get("/runs/fixture-8")
    assert html =~ "Unavailable"
    assert html =~ "No timestamp available"
  end

  test "selected run renders beside the inbox on the same page" do
    html = get("/?filter=needs_attention&selected=fixture-2")
    assert html =~ "class=\"layout has-detail\""
    assert html =~ "Back to inbox"
    assert html =~ "data-run-detail=\"fixture-2\""
  end

  test "refresh re-reads fixtures without changing rendered source" do
    assert get("/") =~ "synthetic fixtures"
    assert get("/") =~ "Factory runs"
    refute File.exists?("console-refresh-marker")
  end
end

defmodule FactoryConsole.ConsoleLiveEmptyTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  @endpoint FactoryConsole.Endpoint

  defp get(path) do
    conn = Phoenix.ConnTest.build_conn() |> Phoenix.ConnTest.get(path)
    conn.resp_body
  end

  test "empty filter shows an empty state instead of a placeholder run" do
    root =
      Path.join(System.tmp_dir!(), "factory-console-empty-#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)

    File.write!(
      Path.join(root, "run.json"),
      Jason.encode!(%{"issue_key" => "AS-999", "issue_id" => "uuid-1"})
    )

    File.write!(
      Path.join(root, "report.json"),
      Jason.encode!(%{
        "issue" => "AS-999",
        "status" => "blocked",
        "summary" => "Prerequisite missing."
      })
    )

    previous = Application.get_env(:factory_console, :run_roots)
    Application.put_env(:factory_console, :run_roots, [root])
    on_exit(fn -> Application.put_env(:factory_console, :run_roots, previous || []) end)

    html = get("/?filter=review_ready")
    assert html =~ "No runs match this filter"
    refute html =~ "AS-999"
  end
end
