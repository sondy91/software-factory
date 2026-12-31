defmodule FactoryConsole.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  scope "/", FactoryConsole do
    live("/", InboxLive)
    live("/runs/:id", DetailLive)
    live("/guild", GuildLive)
  end
end
