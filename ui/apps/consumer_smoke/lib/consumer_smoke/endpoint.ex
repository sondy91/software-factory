defmodule ConsumerSmoke.Layouts do
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html><html lang="en"><head><meta charset="utf-8"/><meta name="viewport" content="width=device-width,initial-scale=1"/><meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()}/><title>Independent UI consumer</title><link rel="stylesheet" href="/liveforge-ui/liveforge_ui.css"/><script defer src="/assets/phoenix.min.js"></script><script defer src="/assets/phoenix_live_view.min.js"></script><script type="module" src="/assets/app.mjs"></script></head><body>{@inner_content}</body></html>
    """
  end
end

defmodule ConsumerSmoke.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(:put_root_layout, html: {ConsumerSmoke.Layouts, :root})
  end

  scope "/" do
    pipe_through(:browser)
    live("/", ConsumerSmoke.SampleLive)
  end
end

defmodule ConsumerSmoke.Endpoint do
  use Phoenix.Endpoint, otp_app: :consumer_smoke
  @session [store: :cookie, key: "_consumer_smoke", signing_salt: "smoke"]
  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]])

  plug(Plug.Static,
    at: "/liveforge-ui",
    from: :liveforge_ui,
    only: ~w(liveforge_ui.css hooks.mjs)
  )

  plug(Plug.Static, at: "/", from: :consumer_smoke, only: ~w(assets))
  plug(Plug.Parsers, parsers: [:urlencoded, :multipart], pass: ["*/*"])
  plug(Plug.Session, @session)
  plug(ConsumerSmoke.Router)
end
