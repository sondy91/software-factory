defmodule LiveforgeUI.FieldAttributes do
  @moduledoc "Shared help/error associations for native fields and field groups."

  def describe(id, help, error, rest) do
    ids =
      [
        rest[:"aria-describedby"] || rest["aria-describedby"],
        help && id <> "-help",
        error && id <> "-error"
      ]
      |> Enum.filter(& &1)
      |> Enum.join(" ")

    %{
      described: if(ids == "", do: nil, else: ids),
      aria_invalid: if(error, do: "true", else: rest[:"aria-invalid"] || rest["aria-invalid"]),
      rest:
        Map.drop(rest, [:"aria-describedby", "aria-describedby", :"aria-invalid", "aria-invalid"])
    }
  end
end
