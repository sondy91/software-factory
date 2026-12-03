defmodule Liveforge.RichResponseTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Liveforge.RichResponse
  alias LiveforgeWeb.RichResponseComponents

  defp render_response(text, opts \\ []) do
    render_component(
      &RichResponseComponents.rich_response/1,
      Keyword.merge([id: "answer", text: text], opts)
    )
  end

  test "HTML, links and images remain inert" do
    html =
      render_response(
        "<script>alert(1)</script>\n\n[bad](javascript:alert(1)) ![alt](https://example.com/x.png) [good](/factory)"
      )

    refute html =~ "<script>"
    refute html =~ "<img"
    refute html =~ "href=\"javascript:"
    assert html =~ "href=\"/factory\""
    assert html =~ "[Image omitted]"
  end

  test "unicode byte cap and independent retained text" do
    source = String.duplicate("é", 10_000)
    result = RichResponse.parse(source, "plain")
    assert result.truncated
    assert byte_size(result.text) <= 16_384
    assert String.valid?(result.text)
    assert :binary.referenced_byte_size(result.text) == byte_size(result.text)
  end

  test "complexity and unsupported structures fall back to text" do
    result = RichResponse.parse(Enum.map_join(1..450, "\n\n", &"paragraph #{&1}"))
    assert result.limited
    assert result.error
    assert [%{type: :plain}] = result.blocks
  end

  test "deep nesting and excess code blocks fall back without dropping content" do
    deep = String.duplicate("> ", 20) <> "deep text"
    assert %{limited: true, text: ^deep} = RichResponse.parse(deep)
    many = Enum.map_join(1..9, "\n\n", fn i -> "```text\nblock #{i}\n```" end)
    assert %{limited: true, text: ^many} = RichResponse.parse(many)
  end

  test "code is escaped, preserved and has unique IDs including unfinished fences" do
    html = render_response("```text\n<script>\n```\n\n```elixir\nIO.puts(1)")
    assert html =~ "answer-code-1"
    assert html =~ "answer-code-2"
    refute html =~ "<script>"
    assert html =~ "&lt;script&gt;"
    assert html =~ "IO.puts"
  end

  test "plain format preserves markdown markers" do
    assert render_response("**hello**", format: "plain") =~ "**hello**"
  end

  test "empty responses explain the awaiting-content state" do
    assert render_response("") =~ "No response content yet."
  end
end
