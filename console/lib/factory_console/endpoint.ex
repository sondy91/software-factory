defmodule FactoryConsole.Endpoint do
  use Phoenix.Endpoint, otp_app: :factory_console

  plug(FactoryConsole.Router)
end
