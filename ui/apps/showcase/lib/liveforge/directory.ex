defmodule Liveforge.Directory do
  @moduledoc "Local factory directories backed by the same session fixtures as the observation view."

  alias Liveforge.{SessionBrowser, TaskIntakeStore, WorkerStore}

  @task_statuses ~w(queued running needs_input ready_for_review completed failed)
  @run_statuses ~w(running needs_input completed failed)
  @agent_statuses ~w(active waiting idle)
  @live_statuses ~w(running needs_input)

  def path(page, filters \\ %{}) do
    base = "/factory/" <> Atom.to_string(page)
    query = filters |> Enum.reject(fn {_, value} -> value in ["", nil] end) |> Enum.sort()
    if query == [], do: base, else: base <> "?" <> URI.encode_query(query)
  end

  def state(page, params) do
    rows = records(page)
    facets = facets(page)
    filters = normalize(page, params, facets)
    visible = rows |> Enum.filter(&matches?(&1, filters, facets)) |> sort(page, filters)
    selected = Enum.find(visible, &(&1.id == filters["selected"]))
    filters = if selected, do: filters, else: Map.delete(filters, "selected")

    %{
      page: page,
      rows: visible,
      selected: selected,
      filters: filters,
      facets: facets,
      totals: Enum.frequencies_by(rows, & &1.status),
      all_count: length(rows)
    }
  end

  def label(value) when is_binary(value),
    do: value |> String.replace("_", " ") |> String.capitalize()

  def tone(status) when status in ["active", "running", "completed"], do: "positive"
  def tone(status) when status in ["needs_input", "waiting"], do: "attention"
  def tone("failed"), do: "negative"
  def tone("ready_for_review"), do: "informative"
  def tone(_), do: "neutral"

  def relative(minutes) when minutes < 60, do: "#{minutes}m ago"
  def relative(minutes), do: "#{div(minutes, 60)}h #{rem(minutes, 60)}m ago"

  def duration(seconds), do: "#{div(seconds, 60)}m #{rem(seconds, 60)}s"

  def recent(nil), do: []

  def recent(session_id) do
    session_id
    |> SessionBrowser.events()
    |> Enum.take(-3)
    |> Enum.reverse()
    |> Enum.map(fn event ->
      %{title: event.title, detail: event.summary, timestamp: event.time}
    end)
  end

  def worker_name(nil), do: "Unassigned"
  def worker_name(worker), do: worker.name

  defp facets(:tasks),
    do: [
      {"status", "Status", display(@task_statuses)},
      {"priority", "Priority", display(~w(high medium low))},
      {"source", "Source", [{"Linear", "Linear"}, {"Manual", "Manual"}]}
    ]

  defp facets(:runs),
    do: [
      {"status", "Status", display(@run_statuses)},
      {"agent", "Agent", Enum.map(workers(), &{&1.id, &1.name})},
      {"time", "Started", [{"hour", "Last hour"}, {"day", "Last 24 hours"}]}
    ]

  defp facets(:agents),
    do: [
      {"status", "Status", display(@agent_statuses)},
      {"role", "Role",
       [
         {"builder", "Builder"},
         {"reviewer", "Reviewer"},
         {"tester", "Tester"},
         {"planner", "Planner"}
       ]}
    ]

  defp display(values), do: Enum.map(values, &{&1, label(&1)})

  defp normalize(page, params, facets) do
    allowed =
      for {key, _, values} <- facets, into: %{}, do: {key, Enum.map(values, &elem(&1, 0))}

    allowed =
      case page do
        :tasks ->
          Map.put(allowed, "view", ["board"])

        :runs ->
          Map.merge(allowed, %{
            "scope" => ["live"],
            "sort" => ~w(started_asc duration_desc duration_asc)
          })

        :agents ->
          allowed
      end

    filters =
      for {key, values} <- allowed, params[key] in values, into: %{}, do: {key, params[key]}

    filters
    |> put_text("q", params["q"], 100)
    |> put_text("selected", params["selected"], 40)
  end

  defp put_text(filters, key, value, limit) when is_binary(value) do
    case value |> String.slice(0, limit) |> String.trim() do
      "" -> filters
      text -> Map.put(filters, key, text)
    end
  end

  defp put_text(filters, _, _, _), do: filters

  defp matches?(row, filters, facets) do
    contains?(row, filters["q"]) and
      Enum.all?(facets, fn {key, _, _} -> matches_facet?(row, key, filters[key]) end) and
      (filters["scope"] != "live" or row.status in @live_statuses)
  end

  defp contains?(_, nil), do: true

  defp contains?(row, query) do
    String.contains?(String.downcase(Enum.join(row.search, " ")), String.downcase(query))
  end

  defp matches_facet?(_, _, nil), do: true
  defp matches_facet?(row, "status", value), do: row.status == value
  defp matches_facet?(row, "priority", value), do: row.priority == value
  defp matches_facet?(row, "source", value), do: row.source == value
  defp matches_facet?(row, "agent", value), do: row.worker.id == value
  defp matches_facet?(row, "role", value), do: row.role_key == value
  defp matches_facet?(row, "time", "hour"), do: row.age_minutes <= 60
  defp matches_facet?(row, "time", "day"), do: row.age_minutes <= 24 * 60

  defp sort(rows, :runs, %{"sort" => "started_asc"}),
    do: Enum.sort_by(rows, & &1.age_minutes, :desc)

  defp sort(rows, :runs, %{"sort" => "duration_desc"}),
    do: Enum.sort_by(rows, & &1.duration_seconds, :desc)

  defp sort(rows, :runs, %{"sort" => "duration_asc"}),
    do: Enum.sort_by(rows, & &1.duration_seconds)

  defp sort(rows, :runs, _), do: Enum.sort_by(rows, & &1.age_minutes)
  defp sort(rows, _, _), do: rows

  defp records(:tasks), do: TaskIntakeStore.list() ++ fixture_tasks()
  defp records(:runs), do: runs()

  defp records(:agents) do
    by_worker = Map.new(runs(), &{&1.worker.id, &1})

    Enum.map(workers(), fn worker ->
      run = by_worker[worker.id]

      status =
        case run && run.status do
          "running" -> "active"
          "needs_input" -> "waiting"
          _ -> "idle"
        end

      Map.merge(worker, %{
        status: status,
        run: run,
        title: worker.name,
        search: [worker.name, worker.role, run && run.title] |> Enum.reject(&is_nil/1)
      })
    end)
  end

  defp workers, do: WorkerStore.list()

  defp runs do
    workers = Map.new(workers(), &{&1.id, &1})

    for {id, task_id, session_id, worker_n, status, age, seconds} <- [
          {"1869", "142", "sf-142", 1, "running", 26, 1089},
          {"1868", "143", "sf-143", 2, "needs_input", 42, 756},
          {"1867", "144", "sf-144", 3, "failed", 84, 483},
          {"1866", "145", "sf-145", 4, "completed", 103, 603}
        ] do
      session = SessionBrowser.find(session_id)
      worker = Map.fetch!(workers, "worker-#{worker_n}")

      %{
        id: id,
        task_id: task_id,
        session_id: session_id,
        title: session.title,
        source_ref: session.issue,
        branch: session.branch,
        activity: session.activity,
        age_minutes: age,
        duration_seconds: seconds,
        status: status,
        worker: worker,
        pull_request: if(id == "1866", do: "#428"),
        search: [id, session.title, session.issue, session.branch, worker.name]
      }
    end
  end

  def fixture_issue_refs do
    fixture_tasks() |> Enum.map(& &1.source_ref) |> Enum.reject(&is_nil/1)
  end

  defp fixture_tasks do
    reported =
      Enum.zip(runs(), [
        {"running", "high", "Linear", "Fix the expired-token fallback and run regression tests.",
         12, nil},
        {"needs_input", "high", "Linear", "Finalize the retry policy before publishing a draft.",
         18, nil},
        {"failed", "medium", "Linear", "Diagnose the stale directory left after a worker exits.",
         57, nil},
        {"ready_for_review", "low", "Linear", "Document worker leases, shutdown, and cleanup.",
         64, "#428"}
      ])
      |> Enum.map(fn {run, {status, priority, source, description, updated, pull_request}} ->
        task(
          run.task_id,
          run.title,
          description,
          status,
          priority,
          source,
          run.source_ref,
          run.worker,
          updated,
          run.id,
          pull_request
        )
      end)

    reported ++
      [
        task(
          "146",
          "Add worker admission limits",
          "Bound concurrent runs by repository.",
          "queued",
          "medium",
          "Manual",
          nil,
          nil,
          75,
          nil,
          nil
        ),
        task(
          "147",
          "Record artifact checksums",
          "Include checksums in exported verification reports.",
          "queued",
          "low",
          "Linear",
          "SF-147",
          WorkerStore.get("worker-5"),
          92,
          nil,
          nil
        ),
        task(
          "141",
          "Set up project verification",
          "Document the test and build checks for new runs.",
          "completed",
          "low",
          "Manual",
          nil,
          WorkerStore.get("worker-5"),
          160,
          nil,
          nil
        )
      ]
  end

  defp task(id, title, description, status, priority, source, reference, worker, age, run, pr) do
    %{
      id: id,
      title: title,
      description: description,
      status: status,
      priority: priority,
      source: source,
      source_ref: reference,
      worker: worker,
      updated: relative(age),
      run_id: run,
      run_label: run && "Run ##{run}",
      pull_request: pr,
      search:
        Enum.reject([id, title, description, source, reference, worker_name(worker)], &is_nil/1)
    }
  end
end
