defmodule FactoryConsole.FoundationLive do
  use Phoenix.LiveView, layout: false

  @impl true
  def render(assigns) do
    ~H"""
    <main>Factory console fixture foundation</main>
    """
  end
end
