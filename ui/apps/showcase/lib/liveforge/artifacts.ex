defmodule Liveforge.Artifacts do
  @moduledoc "Bounded, fictional artifact data and server-side selection. No filesystem access."
  @limit 30
  @session_paths %{
    "sf-142" => "/sessions/sf-142",
    "sf-143" => "/sessions/sf-143",
    "sf-144" => "/sessions/sf-144",
    "sf-145" => "/sessions/sf-145"
  }

  def samples do
    [
      %{
        id: "report-142",
        name: "Preliminary implementation report",
        filename: "implementation-report.txt",
        kind: :report,
        session_id: "sf-142",
        attempt: 2,
        size: 1842,
        content_type: "text/plain",
        preview:
          "Token refresh boundary\n\nUpdating the expiry fallback and regression coverage.\nAttempt 2 is running; verification is pending."
      },
      %{
        id: "patch-142",
        name: "Authentication patch",
        filename: "auth-refresh.patch",
        kind: :patch,
        session_id: "sf-142",
        attempt: 2,
        size: 3268,
        content_type: "text/x-diff",
        preview:
          "diff --git a/lib/auth/token.ex b/lib/auth/token.ex\n--- a/lib/auth/token.ex\n+++ b/lib/auth/token.ex\n@@ -42,2 +42,2 @@\n-  expired?(token)\n+  expired?(token) or refresh_required?(token)"
      },
      %{
        id: "tests-142",
        name: "Regression test log",
        filename: "test-results.log",
        kind: :test_results,
        session_id: "sf-142",
        attempt: 2,
        size: 824,
        content_type: "text/plain",
        preview:
          "$ mix test test/auth/token_refresh_test.exs\n......\nTest run in progress; final results pending."
      }
    ]
  end

  def attributes("artifact_browser", variant) do
    base = %{
      id: "artifacts-#{variant}",
      status: :ready,
      artifacts: samples(),
      selected_id: "report-142"
    }

    case variant do
      "empty" ->
        %{base | artifacts: [], selected_id: nil}

      "failed" ->
        %{base | status: :failed, artifacts: [], selected_id: nil}

      "unknown" ->
        %{
          base
          | artifacts: [%{id: "unknown-1", name: "Unclassified output"}],
            selected_id: "unknown-1"
        }

      _ ->
        base
    end
  end

  def attributes(_, _), do: %{}

  @doc "Keep at most 30 valid, unique records. IDs are never shortened."
  def normalize(items) when is_list(items) do
    items
    |> Enum.take(@limit)
    |> Enum.filter(&(is_map(&1) and valid_id?(Map.get(&1, :id))))
    |> Enum.uniq_by(& &1.id)
    |> Enum.map(fn item ->
      session = text(Map.get(item, :session_id, Map.get(item, :session)), 80, nil)

      %{
        id: :binary.copy(item.id),
        name: text(Map.get(item, :name), 100, "Untitled artifact"),
        filename: text(Map.get(item, :filename), 120, "Unknown filename"),
        kind: kind(Map.get(item, :kind)),
        session: session,
        session_id: session,
        session_path: Map.get(@session_paths, session),
        attempt: positive(Map.get(item, :attempt)),
        size: size(Map.get(item, :size)),
        content_type: text(Map.get(item, :content_type), 100, nil),
        preview: text(Map.get(item, :preview), 8_000, nil)
      }
    end)
  end

  def normalize(_), do: []

  @doc "Select a known ID; ignore forged IDs and retain a valid current selection."
  def select(items, current, requested) do
    entries = normalize(items)

    selected =
      Enum.find(entries, &(&1.id == requested)) || Enum.find(entries, &(&1.id == current)) ||
        List.first(entries)

    if selected, do: selected.id, else: nil
  end

  def kind_label(:report), do: "Report"
  def kind_label(:patch), do: "Patch"
  def kind_label(:test_results), do: "Test results"
  def kind_label(_), do: "Unknown type"
  def format_size(nil), do: "Unknown"
  def format_size(n) when n < 1024, do: "#{n} B"
  def format_size(n), do: "#{:erlang.float_to_binary(n / 1024, decimals: 1)} KB"

  defp valid_id?(id) when is_binary(id),
    do:
      byte_size(id) in 1..80 and String.valid?(id) and
        Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/, id)

  defp valid_id?(_), do: false
  defp kind(k) when k in [:report, :patch, :test_results], do: k
  defp kind(_), do: :unknown
  defp positive(n) when is_integer(n) and n > 0 and n <= 1_000_000, do: n
  defp positive(_), do: nil
  defp size(n) when is_integer(n) and n >= 0 and n <= 1_000_000_000, do: n
  defp size(_), do: nil

  # Inspect only a bounded prefix. An incomplete codepoint at the byte boundary
  # is dropped; malformed UTF-8 inside the prefix uses the fallback.
  defp text(value, max, fallback) when is_binary(value) and byte_size(value) > 0 do
    ceiling = max * 4
    truncated? = byte_size(value) > ceiling
    prefix = binary_part(value, 0, min(byte_size(value), ceiling))

    case :unicode.characters_to_binary(prefix, :utf8, :utf8) do
      valid when is_binary(valid) -> bounded_copy(valid, max)
      {:incomplete, valid, _} when truncated? -> bounded_copy(valid, max)
      _ -> fallback
    end
  end

  defp text(_, _, fallback), do: fallback

  defp bounded_copy(value, max), do: value |> String.slice(0, max) |> :binary.copy()
end
