defmodule Liveforge.Evidence do
  @moduledoc "Bounded presentation data for caller-supplied sources; does not fetch or verify evidence."
  @limit 30
  @input_limit 8_192
  @paths ["/gallery/plan", "/gallery/verification_checks"]

  def normalize(data) when is_map(data) do
    {sources, invalid} = sources(Map.get(data, :sources, []))

    %{
      sources: sources,
      invalid: invalid,
      selected_id: select(sources, Map.get(data, :selected_id))
    }
  end

  def normalize(_), do: normalize(%{sources: nil})

  @doc "Return the canonical, detached ID of a known source, or nil."
  def select(sources, id) when is_list(sources) do
    if valid_id?(id) do
      {candidates, _invalid} = take(sources, @limit, [])

      case Enum.find(candidates, &(is_map(&1) and Map.get(&1, :id) == id)) do
        %{id: canonical} when is_binary(canonical) -> :binary.copy(canonical)
        _ -> nil
      end
    end
  end

  def select(_, _), do: nil

  defp sources(list) when is_list(list) do
    {candidates, invalid_list} = take(list, @limit, [])

    {items, invalid, _} =
      Enum.reduce(candidates, {[], false, MapSet.new()}, fn item, {acc, bad, seen} ->
        id = if is_map(item), do: Map.get(item, :id), else: nil

        if valid_id?(id) and not MapSet.member?(seen, id) do
          id = :binary.copy(id)

          source = %{
            id: id,
            title: text(Map.get(item, :title), 120, 480, "Untitled source"),
            kind: kind(Map.get(item, :kind)),
            excerpt: text(Map.get(item, :excerpt), 600, 2_400, ""),
            path: text(Map.get(item, :path), 240, 960, ""),
            provenance: text(Map.get(item, :provenance), 200, 800, ""),
            url: url(Map.get(item, :url))
          }

          {[source | acc], bad, MapSet.put(seen, id)}
        else
          {acc, true, seen}
        end
      end)

    {Enum.reverse(items), invalid or invalid_list}
  end

  defp sources(_), do: {[], true}

  defp take([], _, acc), do: {Enum.reverse(acc), false}
  defp take([_ | _], 0, acc), do: {Enum.reverse(acc), true}
  defp take([head | tail], remaining, acc), do: take(tail, remaining - 1, [head | acc])
  defp take(_, _, acc), do: {Enum.reverse(acc), true}

  defp valid_id?(id) when is_binary(id),
    do: byte_size(id) > 0 and byte_size(id) <= 80 and String.valid?(id) and String.trim(id) != ""

  defp valid_id?(_), do: false
  defp kind(value) when value in [:repository, :documentation, :test_log, :reference], do: value
  defp kind(_), do: :other

  # Preserve a previous denial on re-normalization; a caller-supplied true flag
  # still cannot authorize anything except an exact allowlisted value.
  defp url(%{value: value} = input) do
    normalized = url(value)
    %{normalized | allowed: Map.get(input, :allowed) == true and normalized.allowed}
  end

  defp url(value) do
    allowed = is_binary(value) and byte_size(value) <= @input_limit and value in @paths
    %{value: text(value, 240, 960, ""), allowed: allowed}
  end

  defp text(value, graphemes, bytes, fallback) when is_binary(value) do
    if byte_size(value) <= @input_limit and String.valid?(value) do
      value
      |> String.graphemes()
      |> Enum.reduce_while({[], 0, 0}, fn g, {acc, n, size} ->
        if n < graphemes and size + byte_size(g) <= bytes,
          do: {:cont, {[g | acc], n + 1, size + byte_size(g)}},
          else: {:halt, {acc, n, size}}
      end)
      |> elem(0)
      |> Enum.reverse()
      |> IO.iodata_to_binary()
      |> :binary.copy()
    else
      fallback
    end
  end

  defp text(_, _, _, fallback), do: fallback

  def attributes("sources", variant) do
    %{
      id: "sources-example",
      data: %{
        sources: if(variant == "empty", do: [], else: sample()),
        selected_id: if(variant == "selected", do: "tests", else: nil)
      }
    }
  end

  def attributes("inline_citation", variant) do
    %{
      id: "citation-example",
      data: %{
        sources: if(variant == "empty", do: [], else: sample()),
        selected_id: if(variant in ["missing", "empty"], do: "missing", else: "architecture")
      }
    }
  end

  def attributes(_, _), do: %{}

  defp sample do
    [
      %{
        id: "architecture",
        title: "Architecture notes",
        kind: :documentation,
        excerpt: "The service stores run state before publishing events.",
        path: "docs/architecture.md",
        provenance: "Repository documentation",
        url: "/gallery/plan"
      },
      %{
        id: "tests",
        title: "Test run",
        kind: :test_log,
        excerpt: "The focused suite completed successfully.",
        path: "test/run.log",
        provenance: "Caller-supplied test log",
        url: "/gallery/verification_checks"
      },
      %{
        id: "reference",
        title: "Design reference",
        kind: :reference,
        excerpt: "A supporting reference supplied by the caller.",
        provenance: "External reference",
        url: "https://example.invalid/reference"
      }
    ]
  end
end
