defmodule LiveforgeWeb.DeliveryFlowTest do
  use ExUnit.Case, async: false

  alias Liveforge.{Directory, PullRequests, TaskIntakeStore}
  alias LiveforgeWeb.{Endpoint, PullRequestLive, TaskIntakeLive, WorkerLive}

  defp response(path), do: Plug.Test.conn(:get, path) |> Endpoint.call([])
  defp socket, do: %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, flash: %{}}}

  test "PR review and its related task and run link back to one another" do
    conn = response("/factory/pull-requests?selected=428&file=readme")
    assert conn.status == 200
    assert conn.resp_body =~ "Open · Draft"
    assert conn.resp_body =~ "Review requested"

    assert conn.resp_body =~ "release the lease" or
             conn.resp_body =~ "lease and shutdown behavior"

    assert conn.resp_body =~ ~s(href="/factory/tasks?selected=145")
    assert conn.resp_body =~ ~s(href="/factory/runs?selected=1866")
    refute conn.resp_body =~ "Open in GitHub"

    for path <- ["/factory/tasks?selected=145", "/factory/runs?selected=1866"] do
      assert response(path).resp_body =~ ~s(href="/factory/pull-requests?selected=428")
    end

    {:noreply, selected} = PullRequestLive.handle_params(%{"selected" => "428"}, "", socket())

    {:noreply, changed} =
      PullRequestLive.handle_event("pull_request_file", %{"file-id" => "readme"}, selected)

    assert {:live, :patch, %{to: "/factory/pull-requests?file=readme&selected=428"}} =
             changed.redirected

    assert {:noreply, ^selected} =
             PullRequestLive.handle_event(
               "pull_request_file",
               %{"file-id" => "unknown"},
               selected
             )
  end

  test "GitHub links are available only for a caller-supplied matching pull request URL" do
    pr = %{
      repository: "example/repo",
      id: "17",
      github_url: "https://github.com/example/repo/pull/17"
    }

    assert PullRequests.github_url(pr) == pr.github_url

    for url <- [
          "https://github.com.evil.invalid/example/repo/pull/17",
          "https://someone@github.com/example/repo/pull/17",
          "https://github.com/example/repo/pull/18",
          "https://github.com/example/other/pull/17",
          "http://github.com/example/repo/pull/17"
        ] do
      assert is_nil(PullRequests.github_url(%{pr | github_url: url}))
    end
  end

  test "task intake saves one local queue record and retains the board on return" do
    initial = TaskIntakeStore.list()
    on_exit(fn -> :sys.replace_state(TaskIntakeStore, fn _ -> initial end) end)
    {:ok, form} = TaskIntakeLive.mount(%{"view" => "board"}, %{}, socket())

    params = %{
      "title" => "Create the fixture release checklist",
      "source" => "Linear",
      "description" => "Describe the preflight steps.",
      "source_ref" => "as-9012",
      "criteria" => "Document the required gates.\nInclude <run> provenance.",
      "priority" => "low"
    }

    {:noreply, saved} = TaskIntakeLive.handle_event("intake_create", %{"task" => params}, form)
    assert {:live, :redirect, %{to: path}} = saved.redirected
    task = hd(TaskIntakeStore.list())
    assert task.status == "queued"
    assert task.source_ref == "AS-9012"
    assert path == Directory.path(:tasks, %{"view" => "board", "selected" => task.id})
    html = response(path).resp_body
    assert html =~ "Acceptance criteria"
    assert html =~ "Include &lt;run&gt; provenance."
    assert html =~ "AS-9012"

    {:noreply, duplicate} =
      TaskIntakeLive.handle_event("intake_create", %{"task" => params}, form)

    assert duplicate.assigns.errors["source_ref"] =~ "already"
    assert TaskIntakeStore.list() == [task | initial]

    {:noreply, rejected} =
      TaskIntakeLive.handle_event(
        "intake_create",
        %{"task" => %{params | "criteria" => " "}},
        form
      )

    assert rejected.assigns.errors["criteria"] == "Enter acceptance criteria."
    refute rejected.redirected
  end

  test "worker save returns to the matching Agents record" do
    storage = :sys.get_state(Liveforge.WorkerStore)
    on_exit(fn -> :sys.replace_state(Liveforge.WorkerStore, fn _ -> storage end) end)
    {:ok, form} = WorkerLive.mount(%{}, %{}, socket())

    {:noreply, saved} =
      WorkerLive.handle_event(
        "save",
        %{
          "worker" => %{
            "name" => "Preview operations worker",
            "role" => "tester",
            "model" => "gpt-6.1-sol",
            "capacity" => "3"
          }
        },
        form
      )

    assert {:live, :redirect, %{to: path}} = saved.redirected
    conn = response(path)
    assert conn.status == 200
    assert conn.resp_body =~ "Preview operations worker"
    assert conn.resp_body =~ "No check-in yet"
    assert conn.resp_body =~ "Offline"
  end

  test "inbox filters keep only the matching item and launch its existing session" do
    conn = response("/factory/inbox?filter=approval")
    assert conn.status == 200
    assert conn.resp_body =~ "Publishing requires approval"
    assert conn.resp_body =~ ~s(href="/sessions/sf-142")
    assert conn.resp_body =~ ~s(href="/factory/runs?selected=1869")
    refute conn.resp_body =~ "Workspace cleanup verification failed"
    assert response("/sessions/sf-142").status == 200
  end
end
