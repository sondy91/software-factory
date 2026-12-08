defmodule Liveforge.TaskIntake do
  @moduledoc "Validation and presentation for factory task intake."

  @repository "software-factory"
  @priorities ~w(high medium low)
  @sources ~w(Manual Linear)

  def repository, do: @repository
  def priorities, do: @priorities
  def sources, do: @sources

  def defaults do
    %{
      "title" => "",
      "description" => "",
      "criteria" => "",
      "priority" => "medium",
      "source" => "Manual",
      "source_ref" => ""
    }
  end

  def validate(params) when is_map(params) do
    values = %{
      "title" => field(params, "title", 121),
      "description" => field(params, "description", 601),
      "criteria" => field(params, "criteria", 1201),
      "priority" => field(params, "priority", 20),
      "source" => field(params, "source", 20),
      "source_ref" => params |> field("source_ref", 32) |> String.upcase()
    }

    errors =
      %{}
      |> require_text(values, "title", 120, "Enter a title.")
      |> require_text(values, "description", 600, "Describe the work.")
      |> require_text(values, "criteria", 1200, "Enter acceptance criteria.")
      |> error_unless("priority", values["priority"] in priorities(), "Select a priority.")
      |> error_unless("source", values["source"] in sources(), "Select a source.")
      |> error_unless(
        "source_ref",
        values["source"] != "Linear" or
          Regex.match?(~r/\A[A-Z][A-Z0-9]{0,9}-[1-9][0-9]{0,8}\z/, values["source_ref"]),
        "Enter a Linear issue key such as AS-123."
      )

    {values, errors}
  end

  def validate(_), do: validate(%{})

  def record(id, values) do
    source = values["source"]
    reference = if source == "Linear", do: values["source_ref"]

    %{
      id: id,
      title: values["title"],
      description: values["description"],
      criteria: values["criteria"],
      repository: @repository,
      status: "queued",
      priority: values["priority"],
      source: source,
      source_ref: reference,
      worker: nil,
      updated: "This preview session",
      run_id: nil,
      run_label: nil,
      pull_request: nil,
      search:
        Enum.reject([id, values["title"], values["description"], source, reference], &is_nil/1)
    }
  end

  defp field(params, key, limit) do
    case params[key] do
      value when is_binary(value) -> value |> String.slice(0, limit) |> String.trim()
      _ -> ""
    end
  end

  defp require_text(errors, values, key, limit, missing) do
    case values[key] do
      "" ->
        Map.put(errors, key, missing)

      value ->
        error_unless(
          errors,
          key,
          String.length(value) <= limit,
          "Use #{limit} characters or fewer."
        )
    end
  end

  defp error_unless(errors, _, true, _), do: errors
  defp error_unless(errors, key, false, reason), do: Map.put(errors, key, reason)
end
