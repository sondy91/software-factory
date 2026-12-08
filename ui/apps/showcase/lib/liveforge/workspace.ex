defmodule Liveforge.Workspace do
  @moduledoc "Validation for the two-pane workspace's client resize receipts."

  @default [60, 40]
  def default_sizes, do: @default
  def initial_state, do: %{sizes: @default, receipt: nil}

  def fixture("vertical"), do: %{id: "workspace-vertical", orientation: "vertical"}
  def fixture("empty"), do: %{id: "workspace-empty", status: :empty}
  def fixture(_), do: %{id: "workspace-default"}

  @doc "Accept exactly two numeric percentages between 20 and 80 that total 100."
  def valid_sizes?([a, b]) when is_number(a) and is_number(b) do
    a >= 20 and a <= 80 and b >= 20 and b <= 80 and abs(a + b - 100) <= 0.02
  end

  def valid_sizes?(_), do: false

  @doc "Record a valid commit; reject malformed or forged payloads without changing state."
  def record_resize(state, %{"sizes" => sizes}) when is_map(state) do
    if valid_sizes?(sizes) do
      Map.merge(state, %{sizes: sizes, receipt: "Layout updated for this session."})
    else
      state
    end
  end

  def record_resize(state, _), do: state

  @doc "Bound and detach caller-provided text before rendering."
  def text(value, fallback, max \\ 240)

  def text(value, fallback, max) when is_binary(value) and byte_size(value) <= max do
    if String.valid?(value), do: :binary.copy(value), else: fallback
  end

  def text(_, fallback, _), do: fallback

  def id(value) do
    value = text(value, "workspace", 80)
    if Regex.match?(~r/\A[a-zA-Z][a-zA-Z0-9_-]*\z/, value), do: value, else: "workspace"
  end

  def context_token(value) do
    case text(value, nil, 80) do
      nil -> nil
      token -> if Regex.match?(~r/\A[a-zA-Z0-9_-]+\z/, token), do: token, else: nil
    end
  end

  def event(value, fallback) do
    value = text(value, fallback, 80)
    if Regex.match?(~r/\A[a-zA-Z][a-zA-Z0-9_:-]*\z/, value), do: value, else: fallback
  end
end
