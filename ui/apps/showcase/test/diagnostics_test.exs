defmodule Liveforge.DiagnosticsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Diagnostics
  alias LiveforgeWeb.DiagnosticComponents

  test "conservative aggregation and filtering" do
    data = %{
      suites: [%{id: "s", tests: [%{id: "a", status: :passed}, %{id: "b", status: :skipped}]}]
    }

    result = Diagnostics.test_results(data)
    assert result.status == :unknown
    assert result.counts.passed == 1
    assert length(hd(Diagnostics.filter_tests(result.suites, "skipped")).tests) == 1
    assert Diagnostics.test_filter(data, "failed", %{"filter" => "forged"}) == "failed"
    assert Diagnostics.test_filter(data, "all", %{"filter" => "running"}) == "running"

    assert Diagnostics.test_results(
             put_in(data, [:suites, Access.at(0), :tests, Access.at(1), :status], :failed)
           ).status == :failed

    assert Diagnostics.test_results(%{suites: []}).status == :unknown
  end

  test "an empty suite keeps a passing run unknown without hiding failures or running tests" do
    data = %{
      suites: [
        %{id: "empty", tests: []},
        %{id: "other", tests: [%{id: "test", status: :passed}]}
      ]
    }

    result = Diagnostics.test_results(data)
    assert result.status == :unknown
    assert result.counts.passed == 1

    assert Diagnostics.test_results(
             put_in(data, [:suites, Access.at(1), :tests, Access.at(0), :status], :failed)
           ).status == :failed

    assert Diagnostics.test_results(
             put_in(data, [:suites, Access.at(1), :tests, Access.at(0), :status], :running)
           ).status == :running
  end

  test "selection rejects foreign IDs and snippets are escaped" do
    data = %{
      error: "<script>bad</script>",
      frames: [%{id: "a", snippet: "<script>alert(1)</script>"}, %{id: "b", framework: true}]
    }

    assert Diagnostics.select_frame(data, "a", %{"frame_id" => "foreign"}) == "a"
    assert Diagnostics.select_frame(data, "a", %{"frame_id" => "b"}) == "b"

    html =
      render_component(&DiagnosticComponents.stack_trace/1,
        id: "trace",
        data: data,
        selected_frame: "a"
      )

    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>"
    assert html =~ "Framework frames (1)"
  end

  test "bounded malformed lists, duplicates and detached binaries" do
    large = :binary.copy("x", 20_000_000)
    id = binary_part(large, 0, 80)
    text = binary_part(large, 0, 100)

    data = %{
      suites: [
        %{id: id, name: text, tests: [%{id: "t", status: :passed}]},
        %{id: id, tests: []} | :bad
      ]
    }

    result = Diagnostics.test_results(data)
    assert result.invalid
    assert result.status == :unknown
    assert [suite] = result.suites
    assert :binary.referenced_byte_size(suite.id) == 80
    assert :binary.referenced_byte_size(suite.name) == 100
    selected = Diagnostics.select_frame(%{frames: [%{id: id}]}, nil, %{"frame_id" => id})
    assert :binary.referenced_byte_size(selected) == 80

    assert Diagnostics.stack_trace(%{frames: Enum.map(1..50, &%{id: Integer.to_string(&1)})}).invalid

    assert length(
             Diagnostics.stack_trace(%{frames: Enum.map(1..50, &%{id: Integer.to_string(&1)})}).frames
           ) == 40

    assert Diagnostics.test_results(%{
             suites: [%{id: "s", tests: [%{id: "t", name: :binary.copy("a", 8193)}]}]
           }).suites
           |> hd()
           |> Map.get(:tests)
           |> hd()
           |> Map.get(:name) == "Test"
  end
end
