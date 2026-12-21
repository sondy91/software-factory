defmodule FactoryConsole.MixProject do
  use Mix.Project

  def project do
    [
      app: :factory_console,
      version: "0.1.0",
      elixir: "~> 1.19",
      deps: [
        {:phoenix, "~> 1.8.16"},
        {:phoenix_live_view, "~> 1.2.13"},
        {:bandit, "~> 1.14.1"},
        {:jason, "~> 1.4.5"},
        {:lazy_html, ">= 0.1.0", only: :test}
      ]
    ]
  end

  def application do
    [mod: {FactoryConsole.Application, []}, extra_applications: [:logger]]
  end
end
