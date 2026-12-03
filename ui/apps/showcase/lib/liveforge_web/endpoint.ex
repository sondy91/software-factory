defmodule LiveforgeWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :liveforge
  @session [store: :cookie, key: "_liveforge", signing_salt: "demo-session", same_site: "Lax"]
  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]])
  plug(Plug.Static, at: "/", from: :liveforge, only: ~w(assets images))
  plug(Plug.RequestId)
  plug(Plug.Parsers, parsers: [:urlencoded, :multipart, :json], json_decoder: Jason)
  plug(Plug.Session, @session)
  plug(LiveforgeWeb.Router)
end
