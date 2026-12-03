defmodule Liveforge.OperationsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.Operations
  alias LiveforgeWeb.OperationComponents
  alias PetalComponents.DataTable.State

  test "events validate sort, search, size and page before the list engine" do
    rows =
      for n <- 1..16, do: %{id: "row-#{n}", name: "Task #{n}", status: "Ready", owner: "Team"}

    state = Operations.transition(rows, %State{}, %{"op" => "page_size", "page_size" => "5"})
    assert state.page_size == 5
    state = Operations.transition(rows, state, %{"op" => "page", "page" => "3"})
    assert state.page == 3
    assert length(elem(Operations.page(rows, state), 0)) == 5
    state = Operations.transition(rows, state, %{"op" => "sort", "field" => "name"})
    assert state.order_by == [{:name, :asc}]
    assert state.page == 1
    state = Operations.transition(rows, state, %{"op" => "search", "term" => "Task 16"})
    assert {[%{id: "row-16"}], %{total: 1}} = Operations.page(rows, state)
    assert Operations.transition(rows, state, %{"op" => "page", "page" => "100"}).page == 1
    assert Operations.transition(rows, state, %{"op" => "sort", "field" => "secret"}) == state

    assert Operations.transition(rows, state, %{"op" => "page_size", "page_size" => "999"}) ==
             state

    assert Operations.transition(rows, state, %{"op" => "select", "id" => "foreign"}) == state
    assert Operations.transition(rows, state, %{"op" => "search", "term" => <<255>>}) == state
  end

  test "fixture offers distinct pages of real queue items" do
    %{rows: rows, state: state} = Operations.table_fixture()
    assert length(rows) == 12
    {first, counted} = Operations.page(rows, state)
    assert length(first) == 5
    assert counted.total == 12
    second_state = Operations.transition(rows, state, %{"op" => "page", "page" => "2"})
    {second, _} = Operations.page(rows, second_state)
    assert length(second) == 5
    assert MapSet.disjoint?(MapSet.new(first, & &1.id), MapSet.new(second, & &1.id))
    assert Enum.all?(Enum.drop(rows, 4), &(Operations.session_path(&1.id) == nil))
  end

  test "page clamps after the dataset shrinks" do
    %{rows: rows, state: state} = Operations.table_fixture()
    {visible, counted} = Operations.page(Enum.take(rows, 4), %{state | page: 3})
    assert counted.page == 1
    assert counted.total == 4
    assert length(visible) == 4
  end

  test "empty search results have a search-specific message" do
    fixture = Operations.table_fixture()

    attrs =
      fixture
      |> Map.put(:id, "search-empty")
      |> Map.put(:state, %{fixture.state | search: "no matching task"})

    html = render_component(&OperationComponents.operations_table/1, attrs)
    assert html =~ "No sessions match your search"
    refute html =~ "No sessions to show"
  end

  test "input is bounded, unique and copied, and malformed rows cannot leak links" do
    large = String.duplicate("x", 100_000)
    borrowed = binary_part("borrowed" <> large, 0, 8)
    row = %{id: borrowed, name: borrowed, status: "Ready", owner: "Team"}

    normalized =
      Operations.normalize_rows(
        [row, row, %{row | id: <<255>>}, %{row | name: <<255>>}] ++
          for(n <- 1..110, do: %{row | id: "id-#{n}"})
      )

    assert length(normalized) <= 100
    assert Enum.count(normalized, &(&1.id == "borrowed")) == 1
    assert :binary.referenced_byte_size(hd(normalized).id) <= 64
    assert :binary.referenced_byte_size(hd(normalized).name) <= 64
    assert Operations.session_path("foreign") == nil
    assert Operations.session_path("sf-142") == "/sessions/sf-142"
  end

  test "renders Petal table and accessible native navigation with fixed links" do
    fixture = Operations.table_fixture()
    html = render_component(&OperationComponents.operations_table/1, Map.put(fixture, :id, "ops"))
    assert html =~ "pc-data-table"
    assert html =~ "href=\"/sessions/sf-142\""
    assert html =~ "Search sessions"
    refute html =~ "PetalDataTable"

    assert render_component(
             &OperationComponents.operations_table/1,
             Map.put(Operations.table_fixture("empty"), :id, "empty")
           ) =~ "No sessions to show"

    nav =
      render_component(&OperationComponents.navigation_sidebar/1, %{
        id: "nav",
        current_path: "/factory"
      })

    assert nav =~ "aria-current=\"page\""
    assert nav =~ "href=\"/factory\""
    assert nav =~ "<details"
    refute nav =~ "role=\"menu\""
    refute nav =~ "https://"

    unknown =
      render_component(&OperationComponents.navigation_sidebar/1, %{
        id: "nav2",
        current_path: "https://evil.example"
      })

    refute unknown =~ "evil.example"
    refute unknown =~ "aria-current=\"page\""
  end
end
