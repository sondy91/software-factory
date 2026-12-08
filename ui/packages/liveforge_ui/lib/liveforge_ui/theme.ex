defmodule LiveforgeUI.Theme do
  @moduledoc "The supported workspace accent themes, in picker order."
  @options [
    {"Neutral", "neutral"},
    {"Mint", "mint"},
    {"Void Violet", "violet"},
    {"Crimson Iron", "crimson"},
    {"Glacier", "glacier"},
    {"Emerald", "emerald"},
    {"Eclipse", "eclipse"},
    {"Slate & Silver", "silver"}
  ]

  def options, do: @options
  def keys, do: Enum.map(@options, &elem(&1, 1))
  def valid?(value), do: value in keys()
  def normalize(value), do: if(valid?(value), do: value, else: "neutral")
end
