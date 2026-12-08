defmodule Liveforge.ChoiceDemo do
  @moduledoc "Bounded local search data for generic choice specimens. No provider or workspace lookup."
  @workers [
    {"Build · Authentication", "worker-auth"},
    {"Review · Authentication", "review-auth"},
    {"Test · Session recovery", "test-session"},
    {"Build · Webhooks", "worker-webhooks"},
    {"Review · Integration", "review-integration"},
    {"Test · Queue scheduler", "test-queue"},
    {"Plan · Execution workflow", "plan-workflow"},
    {"Build · Dashboard", "worker-dashboard"},
    {"Review · Accessibility", "review-a11y"},
    {"Test · Reconnect behavior", "test-reconnect"}
  ]
  def workers, do: @workers
  def ids, do: Enum.map(@workers, &elem(&1, 1))
  def option(value), do: Enum.filter(@workers, &(elem(&1, 1) == value))

  def search(term) when is_binary(term) and byte_size(term) <= 320 do
    query = term |> String.slice(0, 80) |> String.trim() |> String.downcase()

    if query == "offline" do
      %{error: "Search is temporarily unavailable. Try another query.", results: []}
    else
      results =
        @workers
        |> Enum.filter(fn {label, _} -> String.contains?(String.downcase(label), query) end)
        |> Enum.take(8)
        |> Enum.map(fn {text, value} -> %{text: text, value: value} end)

      %{results: results}
    end
  end

  def search(_), do: %{error: "Enter a search of up to 80 characters.", results: []}

  def selections(value) do
    if is_list(value) do
      value
      |> Enum.filter(&(&1 in ~w(stdout stderr events metrics)))
      |> Enum.uniq()
      |> Enum.take(3)
    else
      []
    end
  end
end
