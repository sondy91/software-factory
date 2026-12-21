import Config

config :factory_console, FactoryConsole.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  http: [ip: {127, 0, 0, 1}, port: 4000],
  url: [host: "127.0.0.1"],
  server: false,
  pubsub_server: FactoryConsole.PubSub,
  secret_key_base: String.duplicate("local-fixtures-only-", 4),
  live_view: [signing_salt: "fixture-console"],
  render_errors: [formats: [html: FactoryConsole.ErrorHTML], layout: false]

config :phoenix, :json_library, Jason

config :factory_console,
  run_roots: [],
  max_age_seconds: 3600
