defmodule Liveforge.PrimitivesDemo do
  @moduledoc "Caller state for interactive foundation examples."

  def defaults do
    %{
      "name" => "Preview workspace",
      "notes" => "",
      "profile" => "balanced",
      "acknowledged" => "false",
      "mode" => "review",
      "enabled" => "true",
      "model" => "balanced",
      "tab" => "overview",
      "page" => "1",
      "branch" => "feat/session-recovery",
      "parallelism" => "4",
      "layout" => "list",
      "channels" => ["stdout"],
      "output_channels" => ["stdout", "stderr"],
      "selected_worker" => "worker-auth"
    }
  end

  def normalize(params) when is_map(params) do
    %{
      "name" => text(params["name"], 80),
      "notes" => text(params["notes"], 500),
      "profile" => choice(params["profile"], ~w(balanced fast thorough)),
      "acknowledged" => boolean(params["acknowledged"]),
      "mode" => choice(params["mode"], ~w(review automatic)),
      "enabled" => boolean(params["enabled"]),
      "model" => choice(params["model"], ~w(balanced fast thorough)),
      "tab" => choice(params["tab"], ~w(overview activity)),
      "page" => Integer.to_string(page_number(params["page"])),
      "branch" => text(params["branch"], 80),
      "parallelism" =>
        if(params["parallelism"] in ~w(1 2 3 4 5 6 7 8), do: params["parallelism"], else: "4"),
      "layout" => choice(params["layout"], ~w(list board compact)),
      "channels" => Enum.filter(~w(stdout stderr events), &(&1 in List.wrap(params["channels"]))),
      "output_channels" => Liveforge.ChoiceDemo.selections(params["output_channels"]),
      "selected_worker" =>
        if(params["selected_worker"] in Liveforge.ChoiceDemo.ids(),
          do: params["selected_worker"],
          else: ""
        )
    }
  end

  def normalize(_), do: defaults()

  def errors(values) do
    if String.trim(values["name"]) == "", do: %{"name" => "Enter a workspace name."}, else: %{}
  end

  def page_number(value) when is_binary(value) and byte_size(value) <= 5 do
    case Integer.parse(value) do
      {page, ""} when page in 1..10000 -> page
      _ -> 1
    end
  end

  def page_number(_), do: 1

  defp text(value, max) when is_binary(value), do: String.slice(value, 0, max)
  defp text(_, _), do: ""
  defp choice(value, choices), do: if(value in choices, do: value, else: hd(choices))
  defp boolean("true"), do: "true"
  defp boolean(_), do: "false"
end
