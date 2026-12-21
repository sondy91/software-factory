defmodule FactoryConsole.InboxLiveTest do
  use ExUnit.Case, async: false

  @endpoint FactoryConsole.Endpoint
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  setup do
    root =
      Path.join(System.tmp_dir!(), "factory-console-live-#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)

    File.write!(
      Path.join(root, "run.json"),
      Jason.encode!(%{
        "issue_key" => "AS-999",
        "issue_id" => "uuid-1",
        "issue_url" => "https://linear.app/austins-personal-workspace/issue/AS-999"
      })
    )

    File.write!(
      Path.join(root, "report.json"),
      Jason.encode!(%{
        "issue" => "AS-999",
        "status" => "blocked",
        "summary" => "Prerequisite missing.",
        "tests" => "SECRET-TOKEN-xyz",
        "improvement" => "Install the prerequisite first."
      })
    )

    previous = Application.get_env(:factory_console, :run_roots)
    Application.put_env(:factory_console, :run_roots, [root])
    on_exit(fn -> Application.put_env(:factory_console, :run_roots, previous || []) end)
    {:ok, root: root}
  end

  test "inbox lists a selected real run and detail shows redacted evidence", %{root: root} do
    {:ok, _view, html} = live(Phoenix.ConnTest.build_conn(), "/")
    assert html =~ "AS-999"
    assert html =~ "blocked"

    {:ok, _view, detail_html} =
      live(Phoenix.ConnTest.build_conn(), "/runs/#{Path.basename(root)}")

    assert detail_html =~ "Prerequisite missing."
    assert detail_html =~ "Install the prerequisite first."
    assert detail_html =~ "Tests: missing"
    refute detail_html =~ "SECRET-TOKEN-xyz"
  end

  test "unknown run renders unavailable instead of crashing" do
    {:ok, _view, html} = live(Phoenix.ConnTest.build_conn(), "/runs/nope")
    assert html =~ "Run not found"
  end
end
