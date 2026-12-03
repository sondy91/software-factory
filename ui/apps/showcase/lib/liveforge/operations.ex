defmodule Liveforge.Operations do
  @moduledoc "Bounded in-memory operational table and fixed navigation destinations."
  alias PetalComponents.DataTable.{State, Engine}

  @fields [:name, :status, :owner]
  @routes [
    {"Overview", "/"},
    {"Sessions", "/sessions"},
    {"Workbench", "/workbench"},
    {"Factory", "/factory"},
    {"Tasks", "/factory/tasks"},
    {"Runs", "/factory/runs"},
    {"Agents", "/factory/agents"},
    {"Pull requests", "/factory/pull-requests"},
    {"Inbox", "/factory/inbox"},
    {"Settings", "/factory/settings"},
    {"Gallery", "/gallery"}
  ]
  @session_ids ~w(sf-142 sf-143 sf-144 sf-145)
  def routes, do: @routes
  def session_path(id) when id in @session_ids, do: "/sessions/" <> id
  def session_path(_), do: nil

  def table_fixture(variant \\ "default") do
    rows = [
      %{
        id: "sf-142",
        name: "Fix token refresh expiry handling",
        status: "Running",
        owner: "Wraith-01"
      },
      %{id: "sf-143", name: "Publish queue retry policy", status: "Awaiting", owner: "Wraith-02"},
      %{id: "sf-144", name: "Repair workspace cleanup", status: "Failed", owner: "Wraith-03"},
      %{
        id: "sf-145",
        name: "Document worker lifecycle",
        status: "Complete",
        owner: "Wraith-04"
      },
      %{id: "op-005", name: "Review dependency updates", status: "Queued", owner: "Platform"},
      %{id: "op-006", name: "Check build reproducibility", status: "Queued", owner: "Build"},
      %{
        id: "op-007",
        name: "Audit service permissions",
        status: "In progress",
        owner: "Security"
      },
      %{id: "op-008", name: "Triage failed integration test", status: "Queued", owner: "Quality"},
      %{
        id: "op-009",
        name: "Refresh onboarding notes",
        status: "Complete",
        owner: "Documentation"
      },
      %{
        id: "op-010",
        name: "Review release checklist",
        status: "Awaiting review",
        owner: "Delivery"
      },
      %{id: "op-011", name: "Inspect telemetry gaps", status: "In progress", owner: "Platform"},
      %{id: "op-012", name: "Verify backup restoration", status: "Queued", owner: "Operations"}
    ]

    state =
      if variant == "filtered",
        do: %State{search: "review", page_size: 5},
        else: %State{page_size: 5}

    %{
      rows: normalize_rows(if(variant == "empty", do: [], else: rows)),
      state: state,
      loading: variant == "loading"
    }
  end

  @doc "Accept at most 100 distinct, well-formed rows, copying all retained binaries."
  def normalize_rows(rows) when is_list(rows) do
    rows
    |> Enum.take(100)
    |> Enum.reduce({[], MapSet.new()}, fn row, {acc, seen} ->
      with true <- is_map(row),
           {:ok, id} <- token(Map.get(row, :id)),
           false <- MapSet.member?(seen, id),
           {:ok, name} <- text(Map.get(row, :name)),
           {:ok, status} <- text(Map.get(row, :status)),
           {:ok, owner} <- text(Map.get(row, :owner)) do
        {[%{id: id, name: name, status: status, owner: owner} | acc], MapSet.put(seen, id)}
      else
        _ -> {acc, seen}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  def normalize_rows(_), do: []

  defp token(value) do
    with {:ok, value} <- text(value),
         true <- byte_size(value) <= 64,
         true <- Regex.match?(~r/\A[a-zA-Z0-9_-]+\z/, value),
         do: {:ok, value},
         else: (_ -> :error)
  end

  defp text(value) when is_binary(value) and byte_size(value) <= 256 do
    if String.valid?(value), do: {:ok, :binary.copy(value)}, else: :error
  end

  defp text(_), do: :error

  @doc "Validate Petal event parameters before changing state. Unknown or malformed events are ignored."
  def transition(rows, %State{} = state, params) when is_map(params) do
    safe =
      case params do
        %{"op" => "sort", "field" => field} when field in ["name", "status", "owner"] ->
          %{"op" => "sort", "field" => field}

        %{"op" => "search", "term" => term} when is_binary(term) and byte_size(term) <= 256 ->
          if String.valid?(term), do: %{"op" => "search", "term" => :binary.copy(term)}, else: %{}

        %{"op" => "page_size", "page_size" => size} when size in ["5", "10", "20"] ->
          %{"op" => "page_size", "page_size" => size}

        %{"op" => "page", "page" => page} when is_binary(page) and byte_size(page) <= 3 ->
          case Integer.parse(page) do
            {n, ""} when n > 0 and n <= 100 -> %{"op" => "page", "page" => page}
            _ -> %{}
          end

        _ ->
          %{}
      end

    state = safe_state(state)
    next = State.handle_op(state, safe, fields: @fields)
    {_, counted} = page(rows, next)
    %{next | page: counted.page}
  end

  def transition(_rows, state, _params), do: state

  defp safe_state(state) do
    order =
      case state.order_by do
        [{field, direction} | _] when field in @fields and direction in [:asc, :desc] ->
          [{field, direction}]

        _ ->
          []
      end

    search =
      case text(state.search) do
        {:ok, value} -> value
        _ -> nil
      end

    size = if state.page_size in [5, 10, 20], do: state.page_size, else: 10

    page =
      if is_integer(state.page) and state.page > 0 and state.page <= 100, do: state.page, else: 1

    %State{order_by: order, search: search, page: page, page_size: size}
  end

  @doc "Run the bounded list engine with explicit search fields and a stable ID tiebreaker."
  def page(rows, %State{} = state) do
    state = safe_state(state)
    order = if state.order_by == [], do: [], else: state.order_by ++ [{:id, :asc}]

    rows = normalize_rows(rows)
    engine_state = %{state | order_by: order}
    {visible, counted} = Engine.List.run(rows, engine_state, search_fields: @fields)
    max_page = max(1, div(counted.total + counted.page_size - 1, counted.page_size))

    {visible, counted} =
      if counted.page > max_page do
        Engine.List.run(rows, %{engine_state | page: max_page}, search_fields: @fields)
      else
        {visible, counted}
      end

    {visible, %{counted | order_by: state.order_by}}
  end
end
