# Generate actual Phoenix-rendered page fixtures for the offline review artifact.
directory_paths =
  for page <- [:tasks, :runs, :agents],
      view <- if(page == :tasks, do: [nil, "board"], else: [nil]),
      scope <- if(page == :runs, do: [nil, "live"], else: [nil]),
      sort <-
        if(page == :runs, do: [nil, "started_asc", "duration_asc", "duration_desc"], else: [nil]),
      filters = %{"view" => view, "scope" => scope, "sort" => sort},
      selected <- [nil | Enum.map(Liveforge.Directory.state(page, filters).rows, & &1.id)] do
    Liveforge.Directory.path(page, Map.put(filters, "selected", selected))
  end

delivery_paths =
  [
    "/factory/tasks/new",
    "/factory/tasks/new?view=board",
    "/factory/agents/manage",
    "/factory/agents/manage?worker=worker-1",
    "/factory/agents/manage?worker=worker-5"
  ] ++
    Enum.map(~w(all blocked clarification approval), &Liveforge.Inbox.path/1) ++
    for status <- [nil, "open", "draft"],
        selected <- [nil, "428"],
        file <- if(selected, do: [nil, "lifecycle", "readme"], else: [nil]) do
      Liveforge.PullRequests.path(%{"status" => status, "selected" => selected, "file" => file})
    end

paths =
  [
    "/gallery",
    "/",
    "/sessions",
    "/factory",
    "/workbench",
    "/login",
    "/factory/settings",
    "/foundations",
    "/foundations/lab"
  ] ++
    directory_paths ++
    delivery_paths ++
    Enum.flat_map(Liveforge.SessionBrowser.sessions(), fn s ->
      ["/sessions/" <> s.id, "/sessions/" <> s.id <> "/observe"]
    end) ++
    Enum.flat_map(Liveforge.Catalog.entries(), fn entry ->
      ["/gallery/" <> entry["name"]] ++
        Enum.map(entry["variants"], &("/gallery/" <> entry["name"] <> "?variant=" <> &1))
    end)

pages =
  Map.new(paths, fn path ->
    conn = Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])
    if conn.status != 200, do: raise("render failed: #{path}")
    {path, conn.resp_body}
  end)

File.write!("/tmp/catalog-rendered.json", Jason.encode!(pages))
IO.puts("Rendered #{map_size(pages)} catalog and console routes")
