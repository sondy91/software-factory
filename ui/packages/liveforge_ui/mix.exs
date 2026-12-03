defmodule LiveforgeUI.MixProject do
  use Mix.Project

  def project do
    [
      app: :liveforge_ui,
      version: "0.1.0",
      elixir: "~> 1.18",
      description: "Reusable Phoenix LiveView foundations with scoped styles and optional hooks.",
      deps: deps(),
      package: [
        licenses: ["MIT"],
        links: %{},
        files: [
          "lib",
          "priv/static",
          "registry",
          "third_party",
          "LICENSE",
          "NOTICE",
          "README.md",
          "mix.exs"
        ]
      ]
    ]
  end

  # Rendering library: no endpoint, supervisor, demo stores or background processes.
  def application, do: []

  defp deps do
    [
      {:phoenix_live_view, "~> 1.2.13"},
      {:phoenix_html, "~> 4.4"},
      {:petal_components, "== 4.18.0"},
      {:decimal, "~> 3.2"}
    ]
  end
end
