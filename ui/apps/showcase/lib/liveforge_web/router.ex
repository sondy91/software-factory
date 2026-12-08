defmodule LiveforgeWeb.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router
  import PhoenixStorybook.Router

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(:put_root_layout, html: {LiveforgeWeb.Layouts, :root})
  end

  scope "/" do
    storybook_assets()
  end

  scope "/" do
    pipe_through(:browser)
    live_storybook("/storybook", backend_module: LiveforgeWeb.Storybook)
    get("/sessions/:id/output", LiveforgeWeb.OutputController, :download)
    live("/sessions", LiveforgeWeb.SessionLive, :index)
    live("/sessions/:id/observe", LiveforgeWeb.ObservationLive, :show)
    live("/sessions/:id", LiveforgeWeb.SessionLive, :show)
    live("/login", LiveforgeWeb.LoginLive, :index)
    live("/workbench", LiveforgeWeb.WorkbenchLive, :index)
    live("/factory", LiveforgeWeb.FactoryLive, :index)
    live("/factory/tasks", LiveforgeWeb.DirectoryLive, :tasks)
    live("/factory/runs", LiveforgeWeb.DirectoryLive, :runs)
    live("/factory/agents", LiveforgeWeb.DirectoryLive, :agents)
    live("/factory/tasks/new", LiveforgeWeb.TaskIntakeLive, :new)
    live("/factory/agents/manage", LiveforgeWeb.WorkerLive, :manage)
    live("/factory/pull-requests", LiveforgeWeb.PullRequestLive, :index)
    live("/factory/inbox", LiveforgeWeb.InboxLive, :index)
    live("/factory/settings", LiveforgeWeb.SettingsLive, :index)
    live("/", LiveforgeWeb.ConsoleLive, :console)
    live("/foundations/lab", LiveforgeWeb.FoundationLabLive, :index)
    live("/foundations", LiveforgeWeb.PrimitivesLive, :index)
    live("/gallery", LiveforgeWeb.CatalogLive, :index)
    live("/gallery/:id", LiveforgeWeb.CatalogLive, :show)
  end
end
