defmodule Liveforge.Navigation do
  @moduledoc """
  Bounded fixtures and validation for navigation and execution settings demos.

  All model names and providers are fictional. Settings are local preview data;
  they do not configure a service or grant tool permissions.
  """
  @models [
    %{
      id: "atlas",
      label: "Atlas · Northstar",
      provider: "Northstar",
      tools: true,
      reasoning: true,
      enabled: true
    },
    %{
      id: "swift",
      label: "Swift · Northstar",
      provider: "Northstar",
      tools: true,
      reasoning: false,
      enabled: true
    },
    %{
      id: "scribe",
      label: "Scribe · Lantern",
      provider: "Lantern",
      tools: false,
      reasoning: false,
      enabled: true
    },
    %{
      id: "horizon",
      label: "Horizon · Lantern (unavailable)",
      provider: "Lantern",
      tools: true,
      reasoning: true,
      enabled: false
    }
  ]
  @defaults %{
    "model" => "atlas",
    "reasoning" => "standard",
    "tools" => "enabled",
    "concurrency" => "2",
    "approval" => "ask"
  }
  @commands [
    %{
      id: "console",
      label: "Operations console",
      detail: "Overview and simulation",
      path: "/",
      enabled: true
    },
    %{
      id: "sessions",
      label: "Sessions",
      detail: "Browse local sessions",
      path: "/sessions",
      enabled: true
    },
    %{
      id: "gallery",
      label: "Component gallery",
      detail: "Explore the component catalog",
      path: "/gallery",
      enabled: true
    },
    %{
      id: "future",
      label: "Run a tool",
      detail: "Unavailable in navigation",
      path: nil,
      enabled: false
    }
  ]
  def models, do: @models
  def commands, do: @commands
  def defaults, do: @defaults
  def model(id), do: Enum.find(@models, &(&1.id == id and &1.enabled))

  def path(id) when is_binary(id) do
    case Enum.find(@commands, &(&1.id == id and &1.enabled)) do
      nil -> nil
      command -> command.path
    end
  end

  def path(_), do: nil
  def options, do: Enum.map(@models, &{&1.label, &1.id, [disabled: not &1.enabled]})

  @doc "Validate only fixed keys and bounded strings; returns normalized values and error messages."
  def validate(params) when is_map(params) do
    values = Map.new(@defaults, fn {key, _} -> {key, bounded(Map.get(params, key))} end)
    model = model(values["model"])
    errors = %{}
    errors = if model, do: errors, else: Map.put(errors, "model", "Choose an available model.")

    errors =
      if values["reasoning"] in ~w(off standard deep),
        do: errors,
        else: Map.put(errors, "reasoning", "Choose a reasoning level.")

    errors =
      if values["tools"] in ~w(enabled disabled),
        do: errors,
        else: Map.put(errors, "tools", "Choose a tool setting.")

    errors =
      if values["approval"] in ~w(ask always),
        do: errors,
        else: Map.put(errors, "approval", "Choose an approval policy.")

    errors =
      case Integer.parse(values["concurrency"]) do
        {n, ""} when n in 1..8 -> errors
        _ -> Map.put(errors, "concurrency", "Enter a whole number from 1 to 8.")
      end

    errors =
      if model && !model.reasoning && values["reasoning"] != "off",
        do: Map.put(errors, "reasoning", "This model does not support reasoning."),
        else: errors

    errors =
      if model && !model.tools && values["tools"] == "enabled",
        do: Map.put(errors, "tools", "This model does not support tools."),
        else: errors

    {values, errors}
  end

  def validate(_), do: validate(%{})

  defp bounded(value) when is_binary(value) and byte_size(value) <= 400 do
    if String.valid?(value), do: String.slice(value, 0, 100), else: ""
  end

  defp bounded(_), do: ""
end
