defmodule Liveforge.MixProject do
  use Mix.Project
  def project, do: [app: :liveforge, version: "0.26.0", elixir: "~> 1.18", deps: deps()]
  def application, do: [mod: {Liveforge.Application, []}, extra_applications: [:logger]]

  defp deps do
    [
      {:liveforge_ui, path: "../../packages/liveforge_ui"},
      {:petal_components, path: "../../vendor/petal_components", override: true},
      {:phoenix_html_helpers, path: "../../vendor/phoenix_html_helpers", override: true},
      {:phoenix_ecto, path: "../../vendor/phoenix_ecto", override: true},
      {:ecto, path: "../../vendor/ecto", override: true},
      {:decimal, path: "../../vendor/decimal", override: true},
      {:makeup_eex, path: "../../vendor/makeup_eex", override: true},
      {:makeup_html, path: "../../vendor/makeup_html", override: true},
      {:mdex, path: "../../vendor/mdex", override: true},
      {:makeup, path: "../../vendor/makeup", override: true},
      {:makeup_elixir, path: "../../vendor/makeup_elixir", override: true},
      {:nimble_parsec, path: "../../vendor/nimble_parsec", override: true},
      {:nimble_options, path: "../../vendor/nimble_options", override: true},
      {:rustler_precompiled, path: "../../vendor/rustler_precompiled", override: true},
      {:lumis, path: "../../vendor/lumis", override: true},
      {:mdex_native, path: "../../vendor/mdex_native", override: true},
      {:phoenix_storybook, path: "../../vendor/phoenix_storybook", override: true},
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
