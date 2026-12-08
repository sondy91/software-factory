defmodule Liveforge.ReviewFixtures do
  @moduledoc false
  def attributes("code_block", variant) do
    file = Liveforge.Review.file("sf-142", "token")

    %{
      code:
        case variant do
          "empty" -> ""
          "json" -> Jason.encode!(%{worker: "Wraith-01", status: "running"}, pretty: true)
          _ -> file.after
        end,
      language: if(variant == "json", do: "json", else: "elixir"),
      filename: if(variant == "json", do: "run.json", else: file.path),
      wrap: variant == "wrapped",
      highlight_lines: [3]
    }
  end

  def attributes("file_tree", variant),
    do: %{
      files: if(variant == "empty", do: [], else: Liveforge.Review.files("sf-142")),
      selected_id: "token"
    }

  def attributes("diff_viewer", variant) do
    file =
      case variant do
        "added" ->
          Liveforge.Review.file("sf-142", "test")

        "deleted" ->
          Liveforge.Review.file("sf-142", "notes")

        "empty" ->
          nil

        "binary" ->
          %{id: "binary", path: "assets/worker.bin", binary: true, before: "", after: ""}

        "unchanged" ->
          Liveforge.Review.file("sf-142", "token") |> then(&%{&1 | after: &1.before})

        _ ->
          Liveforge.Review.file("sf-142", "token")
      end

    %{file: file}
  end

  def attributes("trace", variant) do
    entries =
      case variant do
        "empty" -> []
        "complete" -> Liveforge.Review.traces("sf-145")
        "failed" -> Liveforge.Review.traces("sf-144")
        _ -> Liveforge.Review.traces("sf-142")
      end

    %{entries: entries}
  end
end
