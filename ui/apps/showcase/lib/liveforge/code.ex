defmodule Liveforge.Code do
  @moduledoc "Server-side tokenization using existing Makeup lexers, rendered as escaped HEEx spans."
  def lines(code, language) do
    code = String.replace(code, "\r\n", "\n")
    tokens = safe_tokens(code, language)

    {complete, current} =
      Enum.reduce(tokens, {[], []}, fn {type, _, value}, acc ->
        parts = value |> IO.iodata_to_binary() |> String.split("\n", trim: false)

        Enum.with_index(parts)
        |> Enum.reduce(acc, fn {part, i}, {done, line} ->
          token = %{kind: category(type), text: part}
          if i == 0, do: {done, [token | line]}, else: {[Enum.reverse(line) | done], [token]}
        end)
      end)

    Enum.reverse([Enum.reverse(current) | complete])
  end

  defp safe_tokens(code, "elixir") do
    try do
      tokens =
        Makeup.Lexers.ElixirLexer.lex(code, [])
        |> Enum.map(fn {type, meta, value} -> {type, meta, IO.iodata_to_binary([value])} end)

      # Incomplete lexer tokens can contain diagnostic tuples rather than iodata.
      # Highlight only when the token stream reproduces the source exactly.
      flattened = tokens |> Enum.map(fn {_, _, value} -> value end) |> IO.iodata_to_binary()
      if flattened == code, do: tokens, else: [{:text, %{}, code}]
    rescue
      _ -> [{:text, %{}, code}]
    catch
      _, _ -> [{:text, %{}, code}]
    end
  end

  defp safe_tokens(code, _), do: [{:text, %{}, code}]

  defp category(type) do
    name = Atom.to_string(type)

    cond do
      String.starts_with?(name, "keyword") -> "keyword"
      String.starts_with?(name, "string") -> "string"
      String.starts_with?(name, "number") -> "number"
      String.starts_with?(name, "comment") -> "comment"
      String.starts_with?(name, "name") -> "name"
      true -> "text"
    end
  end
end
