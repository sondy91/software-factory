defmodule ConsumerSmoke.MixProject do
  use Mix.Project
  def project, do: [app: :consumer_smoke, version: "0.1.0", elixir: "~> 1.18", deps: deps()]
  def application, do: [mod: {ConsumerSmoke.Application, []}, extra_applications: [:logger]]

  defp deps do
    [
      {:liveforge_ui,
       path: System.get_env("LIVEFORGE_UI_PACKAGE_PATH") || "../../packages/liveforge_ui"},
      {:petal_components, path: "../../vendor/petal_components", override: true},
      {:phoenix_html_helpers, path: "../../vendor/phoenix_html_helpers", override: true},
      {:phoenix_ecto, path: "../../vendor/phoenix_ecto", override: true},
      {:ecto, path: "../../vendor/ecto", override: true},
      {:decimal, path: "../../vendor/decimal", override: true},
      {:phoenix_html, path: "../../vendor/phoenix_html", override: true},
      {:phoenix, path: "../../vendor/phoenix", override: true},
      {:phoenix_live_view, path: "../../vendor/phoenix_live_view", override: true},
      {:bandit, path: "../../vendor/bandit", override: true},
      {:jason, path: "../../vendor/jason", override: true},
      {:phoenix_pubsub, path: "../../vendor/phoenix_pubsub", override: true},
      {:phoenix_template, path: "../../vendor/phoenix_template", override: true},
      {:plug, path: "../../vendor/plug", override: true},
      {:plug_crypto, path: "../../vendor/plug_crypto", override: true},
      {:telemetry, path: "../../vendor/telemetry", override: true},
      {:websock_adapter, path: "../../vendor/websock_adapter", override: true},
      {:websock, path: "../../vendor/websock", override: true},
      {:mime, path: "../../vendor/mime", override: true},
      {:thousand_island, path: "../../vendor/thousand_island", override: true},
      {:hpax, path: "../../vendor/hpax", override: true}
    ]
  end
end
