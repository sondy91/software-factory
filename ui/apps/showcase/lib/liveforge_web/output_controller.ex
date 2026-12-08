defmodule LiveforgeWeb.OutputController do
  use Phoenix.Controller, formats: [:html]

  def download(conn, %{"id" => id} = params) do
    case Liveforge.SessionBrowser.find(id) do
      nil ->
        conn |> put_status(404) |> text("Session not found")

      _ ->
        query = if is_binary(params["query"]), do: String.slice(params["query"], 0, 200), else: ""
        channel = if params["channel"] in ~w(stdout stderr), do: params["channel"], else: "all"
        event_id = if is_binary(params["event_id"]), do: params["event_id"], else: ""

        body =
          Liveforge.SessionBrowser.output(id)
          |> Liveforge.SessionBrowser.filter_output(query, channel, event_id)
          |> Enum.map_join("", &(Jason.encode!(&1) <> "\n"))

        conn
        |> put_resp_content_type("application/x-ndjson")
        |> put_resp_header("content-disposition", "attachment; filename=\"#{id}-output.ndjson\"")
        |> send_resp(200, body)
    end
  end
end
