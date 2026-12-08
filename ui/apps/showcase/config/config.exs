import Config

config :liveforge, LiveforgeWeb.Endpoint,
  url: [host: "localhost"],
  render_errors: [formats: [html: LiveforgeWeb.ErrorHTML], layout: false],
  adapter: Bandit.PhoenixAdapter,
  http: [ip: {0, 0, 0, 0}, port: String.to_integer(System.get_env("PORT", "4000"))],
  server: true,
  secret_key_base:
    "prototype-only-secret-change-before-deployment-012345678901234567890123456789",
  live_view: [signing_salt: "liveforge-demo"],
  pubsub_server: Liveforge.PubSub,
  check_origin: ["//localhost:4000", "//127.0.0.1:4000", "//localhost:43079", "//127.0.0.1:43079"]

config :phoenix, :json_library, Jason
config :logger, level: :warning

if config_env() == :test do
  config :liveforge, LiveforgeWeb.Endpoint, server: false, debug_errors: true
end
