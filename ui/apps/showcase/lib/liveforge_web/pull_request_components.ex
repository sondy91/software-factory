defmodule LiveforgeWeb.PullRequestComponents do
  @moduledoc "Reusable read-only pull request browser and review details."
  use Phoenix.Component
  import LiveforgeWeb.RecordComponents
  import LiveforgeWeb.ReviewComponents, only: [file_tree: 1, diff_viewer: 1]
  import LiveforgeWeb.VerificationComponents, only: [verification_checks: 1]
  alias Liveforge.PullRequests

  attr(:id, :string, required: true)
  attr(:state, :map, required: true)
  attr(:patch, :boolean, default: true)

  def pull_request_browser(assigns) do
    assigns = assign(assigns, :back_path, PullRequests.path(assigns.state.filters))

    ~H"""
    <.record_browser id={@id} back_path={@back_path} back_label="Back to pull requests" patch={@patch}>
      <:results>
        <form class="directory-filters" action={PullRequests.path()} method="get" phx-change={if @patch, do: "pull_request_filter"} phx-submit={if @patch, do: "pull_request_filter"} aria-label="Filter pull requests">
          <label class="directory-search"><span>Search pull requests</span><input type="search" name="q" value={@state.filters["q"]} maxlength="100" phx-debounce="300" placeholder="Search pull requests…" /></label>
          <label><span>Status</span><select name="status"><option value="">All</option><option value="open" selected={@state.filters["status"] == "open"}>Open</option><option value="draft" selected={@state.filters["status"] == "draft"}>Draft</option></select></label>
          <button type="submit">Apply</button>
          <.link :if={@state.filters["q"] || @state.filters["status"]} patch={if @patch, do: PullRequests.path()} href={unless @patch, do: PullRequests.path()} class="directory-clear">Clear filters</.link>
        </form>
        <p :if={@state.rows == []} class="directory-empty">No pull requests match these filters.</p>
        <div :if={@state.rows != []} class="directory-table-scroll" role="region" tabindex="0" aria-label="Pull request results">
          <table class="directory-table"><caption class="sr-only">Matching pull requests</caption><thead><tr><th scope="col">Pull request</th><th scope="col">Status</th><th scope="col">Review</th></tr></thead><tbody>
            <tr :for={pr <- @state.rows} class={@state.selected && @state.selected.id == pr.id && "is-selected"}>
              <th scope="row"><.link patch={if @patch, do: PullRequests.path(Map.put(@state.filters, "selected", pr.id))} href={unless @patch, do: PullRequests.path(Map.put(@state.filters, "selected", pr.id))} aria-current={if @state.selected && @state.selected.id == pr.id, do: "true"}>#{pr.id} · {pr.title}</.link><div class="small muted">{pr.repository} · {pr.branch}</div></th>
              <td>{state_label(pr)}</td><td>{review_label(pr.review)}</td>
            </tr>
          </tbody></table>
        </div>
      </:results>
      <:detail :if={@state.selected}>
        <.pull_request_detail id={@id <> "-detail"} pull_request={@state.selected} file={@state.file} selectable={@patch} />
      </:detail>
    </.record_browser>
    """
  end

  attr(:id, :string, required: true)
  attr(:pull_request, :map, required: true)
  attr(:file, :map, default: nil)
  attr(:selectable, :boolean, default: true)

  def pull_request_detail(assigns) do
    assigns = assign(assigns, :github_url, PullRequests.github_url(assigns.pull_request))

    ~H"""
    <.record_detail id={@id} title={"##{@pull_request.id} · #{@pull_request.title}"} description={@pull_request.description}>
      <:actions>
        <a :if={@github_url} class="directory-action directory-action--primary" href={@github_url} rel="noreferrer">Open in GitHub</a>
        <a class="directory-action" href={Liveforge.Directory.path(:tasks, %{"selected" => @pull_request.task_id})}>View task</a>
        <a class="directory-action" href={Liveforge.Directory.path(:runs, %{"selected" => @pull_request.run_id})}>View run</a>
      </:actions>
      <:facts><dl class="directory-facts">
        <div><dt>Status</dt><dd>{state_label(@pull_request)}</dd></div>
        <div><dt>Review</dt><dd>{review_label(@pull_request.review)}</dd></div>
        <div><dt>Repository</dt><dd>{@pull_request.repository}</dd></div>
        <div><dt>Branches</dt><dd><code>{@pull_request.branch}</code> → <code>{@pull_request.base}</code></dd></div>
        <div><dt>Task</dt><dd>#{@pull_request.task_id}</dd></div><div><dt>Run</dt><dd>#{@pull_request.run_id}</dd></div>
      </dl></:facts>
      <.verification_checks id={@id <> "-checks"} data={@pull_request.checks} />
      <div class="review-panels"><.file_tree id={@id <> "-files"} files={@pull_request.files} selected_id={@file && @file.id} on_select={if @selectable, do: "pull_request_file"} /><.diff_viewer id={@id <> "-diff"} file={@file} /></div>
    </.record_detail>
    """
  end

  defp state_label(%{draft: true, state: "open"}), do: "Open · Draft"
  defp state_label(%{state: "open"}), do: "Open"
  defp state_label(%{state: state}), do: String.capitalize(state)
  defp review_label("review_requested"), do: "Review requested"
  defp review_label("approved"), do: "Approved"
  defp review_label("changes_requested"), do: "Changes requested"
  defp review_label(_), do: "No review"
end
