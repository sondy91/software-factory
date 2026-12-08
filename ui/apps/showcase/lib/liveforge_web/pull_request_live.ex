defmodule LiveforgeWeb.PullRequestLive do
  @moduledoc "Read-only, URL-addressable pull request fixture review."
  use Phoenix.LiveView, layout: false
  import LiveforgeWeb.DirectoryComponents
  import LiveforgeWeb.PullRequestComponents
  alias Liveforge.PullRequests

  def mount(_, _, socket), do: {:ok, socket}

  def handle_params(params, _, socket),
    do: {:noreply, assign(socket, :review, PullRequests.state(params))}

  def handle_event("pull_request_filter", params, socket) when is_map(params) do
    state = PullRequests.state(Map.take(params, ~w(q status)))
    {:noreply, push_patch(socket, to: PullRequests.path(state.filters), replace: true)}
  end

  def handle_event("pull_request_file", %{"file-id" => id}, socket) do
    review = socket.assigns.review

    if review.selected && Enum.any?(review.selected.files, &(&1.id == id)) do
      params = review.filters |> Map.put("selected", review.selected.id) |> Map.put("file", id)
      {:noreply, push_patch(socket, to: PullRequests.path(params))}
    else
      {:noreply, socket}
    end
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <.factory_shell current={:pull_requests} title="Pull requests" subtitle="Review proposed changes and their reported checks.">
      <p class="directory-preview-note muted small">Sample data for a read-only preview. No provider is connected.</p>
      <.pull_request_browser id="pull-requests" state={@review} />
    </.factory_shell>
    """
  end
end
