defmodule FactoryConsole.Endpoint do
  use Phoenix.Endpoint, otp_app: :factory_console

  @session_options [
    store: :cookie,
    key: "_factory_console_key",
    signing_salt: "fixture-console",
    same_site: "Lax"
  ]

  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]])

  plug(Plug.Static,
    at: "/",
    from: :factory_console,
    gzip: false,
    only: ~w(css js)
  )

  plug(Plug.Session, @session_options)

  plug(Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Jason
  )

  plug(FactoryConsole.Router)
end
