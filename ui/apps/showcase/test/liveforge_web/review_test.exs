defmodule Liveforge.ReviewTest do
  use ExUnit.Case, async: false
  import Phoenix.Component
  import LiveforgeWeb.ReviewComponents
  alias Liveforge.Review
  alias LiveforgeWeb.SessionLive
  defp response(path), do: Plug.Test.conn(:get, path) |> LiveforgeWeb.Endpoint.call([])

  defp session_socket do
    initial = %Phoenix.LiveView.Socket{
      assigns: %{
        __changed__: %{},
        selected_event: nil,
        output_query: "",
        channel: "all",
        correlated_event: ""
      }
    }

    {:noreply, socket} = SessionLive.handle_params(%{"id" => "sf-142"}, "", initial)
    socket
  end

  test "server tokens preserve source and classify existing Elixir grammar" do
    source = "def refresh(token) do\n  # preserve <xml> & text\n  {:ok, \"value\"}\nend\n"
    lines = Liveforge.Code.lines(source, "elixir")
    assert Enum.map_join(lines, "\n", fn tokens -> Enum.map_join(tokens, & &1.text) end) == source
    assert Enum.any?(List.flatten(lines), &(&1.kind == "string"))
    assert Enum.any?(List.flatten(lines), &(&1.kind == "comment"))

    assert Liveforge.Code.lines("<script>raw</script>", "unknown") |> hd() |> hd() == %{
             kind: "text",
             text: "<script>raw</script>"
           }
  end

  test "code block escapes source in visible code and clipboard source and bounds previews" do
    assigns = %{__changed__: %{}, code: "</textarea><script>alert(1)</script>"}

    html =
      Phoenix.HTML.Safe.to_iodata(~H"""
      <.code_block id="hostile-code" code={@code} language="text"/>
      """)
      |> IO.iodata_to_binary()

    refute html =~ "<script>alert(1)</script>"
    assert html =~ "&lt;script&gt;"
    assert html =~ "data-code-source"
    assert html =~ "data-copy-feedback"
    assigns = %{__changed__: %{}, code: String.duplicate("x", 100_001)}

    bounded =
      Phoenix.HTML.Safe.to_iodata(~H"""
      <.code_block id="large-code" code={@code}/>
      """)
      |> IO.iodata_to_binary()

    assert bounded =~ "Preview limited to 100,000 characters"
    refute bounded =~ String.duplicate("x", 100_001)
  end

  test "unified diff maintains both line counters across inserts and deletes" do
    {:ok, rows} = Review.diff_rows("first\nremoved\nlast\n", "first\nadded\nlast\n")

    assert Enum.map(rows, &{&1.kind, &1.old, &1.new}) == [
             {:eq, 1, 1},
             {:del, 2, nil},
             {:ins, nil, 2},
             {:eq, 3, 3}
           ]

    assert {:ok, []} == Review.diff_rows("", "")

    assert {:ok, [%{kind: :ins, old: nil, new: 1, text: "added"}]} ==
             Review.diff_rows("", "added\n")

    assert {:ok, [%{kind: :del, old: 1, new: nil, text: "removed"}]} ==
             Review.diff_rows("removed\n", "")

    assert Review.diff_rows(String.duplicate("line\n", 2001), "") == {:error, :too_large}
  end

  test "file selection uses fixture IDs and never opens a supplied path" do
    socket = session_socket()
    {:noreply, selected} = SessionLive.handle_event("select_file", %{"file-id" => "test"}, socket)
    assert selected.assigns.selected_file.status == "added"

    {:noreply, ignored} =
      SessionLive.handle_event("select_file", %{"file-id" => "../../etc/passwd"}, selected)

    assert ignored.assigns.selected_file == selected.assigns.selected_file
    assert Review.file("missing-session", "token") == nil
    assert Review.files("sf-145") == []
  end

  test "nested traces correlate only to emitted events and have stable unique IDs" do
    for session <- Liveforge.SessionBrowser.sessions() do
      [root] = Review.traces(session.id)
      assert root.duration_ms >= 0

      assert Enum.all?(root.children, fn child ->
               Enum.any?(Liveforge.SessionBrowser.events(session.id), &(&1.id == child.event_id))
             end)

      ids = [root.id | Enum.map(root.children, & &1.id)]
      assert length(ids) == length(Enum.uniq(ids))
    end

    assert Review.traces("missing") == []
  end

  test "composed session renders code, changes and traces, with empty artifacts elsewhere" do
    page = response("/sessions/sf-142")
    assert page.status == 200

    for id <- ["explorer-trace", "explorer-files", "explorer-diff", "explorer-source"],
        do: assert(page.resp_body =~ "id=\"#{id}\"")

    assert page.resp_body =~ "syntax-string" or page.resp_body =~ "syntax-name"
    assert response("/sessions/sf-145").resp_body =~ "No changed files"
    assert response("/gallery/diff_viewer?variant=binary").resp_body =~ "Binary content cannot"
  end
end
