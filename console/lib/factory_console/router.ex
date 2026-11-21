defmodule FactoryConsole.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  scope "/", FactoryConsole do
    live("/", FoundationLive)
  end
end
