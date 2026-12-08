defmodule Liveforge.RichResponse do
  @moduledoc "Bounded, allowlisted Markdown for response previews."
  alias MDExNative.Comrak, as: C
  @max_bytes 16_384
  @routes ~w(/factory /workbench /sessions /sessions/sf-142 /gallery)

  def parse(input, format \\ "markdown") do
    input = if is_binary(input), do: input, else: ""
    truncated = byte_size(input) > @max_bytes
    bounded = binary_part(input, 0, min(byte_size(input), @max_bytes))
    {text, invalid} = valid_prefix(bounded, truncated)
    text = :binary.copy(text)

    base = %{
      text: text,
      blocks: [],
      truncated: truncated,
      limited: false,
      error: if(invalid, do: "Invalid UTF-8 was omitted.", else: nil)
    }

    cond do
      invalid -> %{base | blocks: [%{type: :plain, text: text}]}
      format == "plain" -> %{base | blocks: [%{type: :plain, text: text}]}
      true -> parse_markdown(base)
    end
  end

  defp valid_prefix(binary, truncated) do
    case :unicode.characters_to_binary(binary) do
      value when is_binary(value) -> {value, false}
      {:incomplete, prefix, _} when truncated -> {prefix, false}
      {_, prefix, _} -> {prefix, true}
    end
  end

  defp parse_markdown(base) do
    case C.parse_document(base.text, budget: [parse_time: 100, parse_memory: 8_388_608]) do
      {:ok, %{nodes: nodes}} ->
        case convert_list(nodes, 0, %{count: 0, code: 0}) do
          {:ok, blocks, _} ->
            %{base | blocks: blocks}

          {:error, :limit} ->
            fallback(base, "Markdown preview exceeded its complexity limit.")

          {:error, :unsupported} ->
            fallback(base, "Markdown contains unsupported content; showing plain text.")
        end

      _ ->
        fallback(base, "Markdown could not be parsed; showing plain text.")
    end
  rescue
    _ -> fallback(base, "Markdown could not be parsed; showing plain text.")
  catch
    _, _ -> fallback(base, "Markdown could not be parsed; showing plain text.")
  end

  defp fallback(base, message),
    do: %{base | blocks: [%{type: :plain, text: base.text}], limited: true, error: message}

  defp convert_list(_, depth, _) when depth > 12, do: {:error, :limit}

  defp convert_list(nodes, depth, state) do
    Enum.reduce_while(nodes, {:ok, [], state}, fn node, {:ok, acc, state} ->
      if state.count >= 400 do
        {:halt, {:error, :limit}}
      else
        case convert(node, depth, %{state | count: state.count + 1}) do
          {:ok, result, next} -> {:cont, {:ok, [result | acc], next}}
          error -> {:halt, error}
        end
      end
    end)
    |> case do
      {:ok, nodes, state} -> {:ok, Enum.reverse(nodes), state}
      error -> error
    end
  end

  defp convert(%C.CodeBlock{literal: literal, info: info}, _, %{code: count} = state)
       when count < 8 do
    language = if String.split(info) |> List.first() == "elixir", do: "elixir", else: "text"

    {:ok, %{type: :code_block, text: :binary.copy(literal), language: language, index: count + 1},
     %{state | code: count + 1}}
  end

  defp convert(%C.CodeBlock{}, _, _), do: {:error, :limit}
  defp convert(%C.Text{literal: text}, _, state), do: leaf(:text, text, state)
  defp convert(%C.Code{literal: text}, _, state), do: leaf(:code, text, state)
  defp convert(%C.HtmlInline{literal: text}, _, state), do: leaf(:text, text, state)
  defp convert(%C.HtmlBlock{literal: text}, _, state), do: leaf(:plain, text, state)
  defp convert(%C.SoftBreak{}, _, state), do: leaf(:text, "\n", state)
  defp convert(%C.LineBreak{}, _, state), do: leaf(:break, "", state)
  defp convert(%C.ThematicBreak{}, _, state), do: leaf(:rule, "", state)
  defp convert(%C.Image{}, _, state), do: leaf(:text, "[Image omitted]", state)

  defp convert(%C.Link{nodes: nodes, url: url}, depth, state),
    do:
      branch(if(url in @routes, do: :link, else: :inert), nodes, depth, state, %{
        href: if(url in @routes, do: :binary.copy(url), else: nil)
      })

  defp convert(%C.List{nodes: nodes, list_type: type, start: start}, depth, state),
    do:
      branch(if(type == :ordered, do: :ordered, else: :unordered), nodes, depth, state, %{
        start: start
      })

  defp convert(%C.Heading{nodes: nodes, level: level}, depth, state),
    do: branch(if(level <= 2, do: :heading3, else: :heading4), nodes, depth, state)

  defp convert(%{__struct__: module, nodes: nodes}, depth, state)
       when module in [C.Paragraph, C.BlockQuote, C.ListItem, C.Emph, C.Strong] do
    type =
      %{
        C.Paragraph => :paragraph,
        C.BlockQuote => :quote,
        C.ListItem => :item,
        C.Emph => :em,
        C.Strong => :strong
      }[module]

    branch(type, nodes, depth, state)
  end

  defp convert(_, _, _), do: {:error, :unsupported}
  defp leaf(type, text, state), do: {:ok, %{type: type, text: :binary.copy(text)}, state}

  defp branch(type, nodes, depth, state, extra \\ %{}) do
    case convert_list(nodes, depth + 1, state) do
      {:ok, children, state} -> {:ok, Map.merge(%{type: type, children: children}, extra), state}
      error -> error
    end
  end

  def fixture(variant) do
    base = %{
      text:
        "## A clear response\n\nUse **small steps** and *review* the result.\n\n- Inspect the change\n- Run the checks",
      status: "complete",
      format: "markdown"
    }

    case variant do
      "streaming" ->
        %{
          base
          | text: "Working through the example:\n\n```elixir\nEnum.map(items, &inspect/1)",
            status: "streaming"
        }

      "code" ->
        %{base | text: "```elixir\n\nIO.puts(\"Hello\")\n```"}

      "plain" ->
        %{base | text: "Plain text keeps **markers** as written.", format: "plain"}

      "empty" ->
        %{base | text: ""}

      "restricted" ->
        %{
          base
          | text:
              "[Local](/factory) and [external](https://example.org). ![Preview](https://example.org/image.png)"
        }

      _ ->
        base
    end
  end
end
