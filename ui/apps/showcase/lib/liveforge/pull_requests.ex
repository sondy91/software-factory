defmodule Liveforge.PullRequests do
  @moduledoc "URL-addressable pull request review data and local fixtures."

  def fixtures do
    [
      %{
        id: "428",
        title: "Document worker lifecycle",
        repository: "software-factory",
        branch: "docs/worker-lifecycle",
        base: "main",
        state: "open",
        draft: true,
        review: "review_requested",
        task_id: "145",
        run_id: "1866",
        description: "Document worker leases, shutdown, and cleanup.",
        checks: Liveforge.Verification.fixture("verification_checks", "default").data,
        files: [
          %{
            id: "lifecycle",
            path: "docs/worker-lifecycle.md",
            language: "text",
            status: "added",
            binary: false,
            before: "",
            after:
              "# Worker lifecycle\n\nWorkers acquire a lease before starting work.\nOn shutdown, release the lease and clean up the workspace.\n"
          },
          %{
            id: "readme",
            path: "README.md",
            language: "text",
            status: "modified",
            binary: false,
            before: "# Software Factory\n\nSee the setup guide for installation.\n",
            after:
              "# Software Factory\n\nSee the setup guide for installation.\nSee the worker lifecycle guide for lease and shutdown behavior.\n"
          }
        ]
      }
    ]
  end

  def state(params, records \\ fixtures()) do
    q = clean(params["q"], 100)
    status = if params["status"] in ~w(open draft), do: params["status"], else: nil
    selected_id = clean(params["selected"], 80)
    file_id = clean(params["file"], 80)
    filters = %{"q" => q, "status" => status}

    rows =
      Enum.filter(records, fn pr ->
        matches_query =
          is_nil(q) or
            String.contains?(
              String.downcase(Enum.join([pr.id, pr.title, pr.repository, pr.branch], " ")),
              String.downcase(q)
            )

        matches_status =
          is_nil(status) or (status == "draft" and pr.draft) or
            (status == "open" and pr.state == "open" and !pr.draft)

        matches_query and matches_status
      end)

    selected = Enum.find(rows, &(&1.id == selected_id))

    file =
      if selected,
        do: Enum.find(selected.files, &(&1.id == file_id)) || List.first(selected.files)

    %{rows: rows, selected: selected, file: file, filters: filters}
  end

  def path(params \\ %{}) do
    query =
      params
      |> Enum.reject(fn {_, value} -> is_nil(value) or value == "" end)
      |> Enum.sort()
      |> URI.encode_query()

    if query == "", do: "/factory/pull-requests", else: "/factory/pull-requests?" <> query
  end

  @doc "Accept a caller-supplied GitHub PR URL only for the matching repository and number."
  def github_url(%{repository: repository, id: id, github_url: url})
      when is_binary(url) and is_binary(repository) and is_binary(id) do
    if Regex.match?(~r/\A[A-Za-z0-9][A-Za-z0-9-]{0,38}\/[A-Za-z0-9_.-]+\z/, repository) and
         Regex.match?(~r/\A[1-9][0-9]*\z/, id) and
         url == "https://github.com/#{repository}/pull/#{id}",
       do: url
  end

  def github_url(_), do: nil

  defp clean(value, max) when is_binary(value) do
    value = value |> String.trim() |> String.slice(0, max)
    if value == "", do: nil, else: value
  end

  defp clean(_, _), do: nil
end
