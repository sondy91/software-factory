import Config
config :consumer_smoke, ConsumerSmoke.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  http: [ip: {127, 0, 0, 1}, port: 4100],
  secret_key_base: String.duplicate("consumer-smoke-demo-key-", 4),
  live_view: [signing_salt: "ui-smoke"],
  pubsub_server: ConsumerSmoke.PubSub,
  check_origin: ["//localhost:4100", "//127.0.0.1:4100"]
config :phoenix, :json_library, Jason
config :logger, level: :warning
