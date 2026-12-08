defmodule Liveforge.RichStreamingTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  alias Liveforge.{ResponseDemo, ResponseState, RichResponse}
  alias LiveforgeWeb.{ResponseComponents, RichResponseComponents}

  test "every fragment prefix renders with source disclosure and stable code identifiers" do
    {:ok, server} = start_supervised({ResponseDemo, name: nil, auto: false})
    ResponseDemo.act("start", server)

    for seq <- 1..4 do
      ResponseDemo.tick(server)
      state = ResponseDemo.snapshot(server)

      html =
        render_component(&ResponseComponents.streaming_response/1, id: "stream", state: state)

      assert html =~ "Source text"
      assert html =~ Phoenix.HTML.safe_to_string(Phoenix.HTML.html_escape(state.text))
      assert state.cursor == seq
      ids = Regex.scan(~r/\sid="([^"]+)"/, html) |> Enum.map(&List.last/1)
      assert length(ids) == length(Enum.uniq(ids))
      if seq >= 2, do: assert(html =~ "stream-rich-code-1")
    end

    assert ResponseDemo.snapshot(server).status == "complete"
  end

  test "incomplete Elixir strings and sigils fall back to faithful plain code" do
    for code <- ["\"", "~r/[", "\"\"\"\nunterminated", "foo(\"abc", "\nhello\n"] do
      text = "```elixir\n" <> code

      html =
        render_component(&RichResponseComponents.rich_response/1,
          id: "partial",
          text: text,
          status: "streaming"
        )

      assert html =~ "partial-code-1"
      [block] = RichResponse.parse(text).blocks

      rendered =
        Liveforge.Code.lines(block.text, "elixir")
        |> Enum.map_join("\n", fn line -> Enum.map_join(line, & &1.text) end)

      assert rendered == block.text
    end
  end

  test "code textarea includes the sentinel LF required to preserve a leading blank line" do
    html =
      render_component(&LiveforgeWeb.ReviewComponents.code_block/1,
        id: "leading",
        code: "\nhello\n",
        language: "text"
      )

    assert html =~ ~r/data-code-source[^>]*>\n\nhello\n<\/textarea>/
    message = %{Liveforge.MessageActions.fixture("default").message | text: "\nhello\n"}

    html =
      render_component(&LiveforgeWeb.MessageActionComponents.message_actions/1,
        id: "message-leading",
        message: message
      )

    assert html =~ ~r/Message text for manual copying">\n\nhello\n<\/textarea>/
  end

  test "plain response format preserves markers and bypasses rich rendering" do
    {:ok, state} = ResponseState.new() |> ResponseState.start()

    {:ok, state} =
      ResponseState.append(state, %{
        epoch: state.epoch,
        run_id: state.run_id,
        seq: 1,
        text: "**literal** <script>alert(1)</script>"
      })

    html =
      render_component(&ResponseComponents.streaming_response/1,
        id: "plain-response",
        state: state,
        format: "plain"
      )

    assert html =~ "**literal**"
    assert html =~ "&lt;script&gt;"
    refute html =~ "id=\"plain-response-rich\""
    refute html =~ "<script>"
  end
end
