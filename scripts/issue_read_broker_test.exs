Code.require_file("issue_read_broker.exs", __DIR__)
ExUnit.start()

defmodule IssueReadBrokerTest do
  use ExUnit.Case, async: false

  @issue "11111111-1111-1111-1111-111111111111"
  @owner "22222222-2222-2222-2222-222222222222"
  @other "33333333-3333-3333-3333-333333333333"

  setup do
    root = Path.join(System.tmp_dir!(), "broker-read-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)

    upstream = %{
      "id" => @issue,
      "identifier" => "AS-83",
      "title" => "Prove one brokered action through worker continuation",
      "state" => "In Progress",
      "assignee_id" => @owner,
      "url" => "https://linear.app/acme/issue/AS-83",
      "description" => "untrusted body that must never be released",
      "comments" => [%{"body" => "private comment"}],
      "api_key" => "lin_api_must_not_leak"
    }

    fetcher = fn id -> if id == @issue, do: {:ok, upstream}, else: {:error, :not_found} end

    caller = self()

    deliver = fn filtered ->
      send(caller, {:delivered, filtered})

      {:ok,
       %{
         "pr_url" => "https://github.com/acme/repo/pull/42",
         "draft" => true,
         "review" => "passed"
       }}
    end

    policy = %{
      run: "run-83",
      issue_id: @issue,
      owner_id: @owner,
      fetcher: fetcher,
      deliver: deliver
    }

    {:ok, pid} = IssueReadBroker.start_link(root, policy)

    request = %{
      "id" => "req-0001",
      "run" => "run-83",
      "issue_id" => @issue,
      "operation" => "read",
      "target" => "issue",
      "reason" => "Worker needs the current state of its assigned issue",
      "evidence" => "Stopped before continuing",
      "expires_at" => System.system_time(:second) + 120
    }

    %{pid: pid, root: root, policy: policy, request: request, upstream: upstream}
  end

  test "request, decision, filtered execution and one bounded continuation", c do
    :ok = IssueReadBroker.request(c.pid, c.request)
    assert {:ok, %{request: r, verdict: :pending}} = IssueReadBroker.review(c.pid, "req-0001")

    assert r == c.request
    assert {:error, :not_approved} = IssueReadBroker.execute(c.pid, c.request)
    assert {:error, :not_completed} = IssueReadBroker.continue(c.pid, c.request)

    :ok = IssueReadBroker.decide(c.pid, c.request, :approve)
    assert {:ok, filtered} = IssueReadBroker.execute(c.pid, c.request)

    assert filtered == %{
             "identifier" => "AS-83",
             "title" => "Prove one brokered action through worker continuation",
             "state" => "In Progress",
             "assignee_id" => @owner,
             "url" => "https://linear.app/acme/issue/AS-83"
           }

    refute inspect(filtered) =~ "untrusted body"
    refute inspect(filtered) =~ "lin_api_"
    assert {:error, :not_approved} = IssueReadBroker.execute(c.pid, c.request)

    assert {:ok, delivery} = IssueReadBroker.continue(c.pid, c.request)
    assert delivery["draft"] == true
    assert delivery["review"] == "passed"
    assert_received {:delivered, ^filtered}
    assert {:error, :already_continued} = IssueReadBroker.continue(c.pid, c.request)

    journal = File.read!(Path.join(c.root, "broker-session.jsonl"))
    refute journal =~ "untrusted body"
    refute journal =~ c.request["reason"]
    refute journal =~ "lin_api_"

    assert Bitwise.band(File.stat!(Path.join(c.root, "broker-session.jsonl")).mode, 0o777) ==
             0o600
  end

  test "denial cannot be replaced or executed", c do
    :ok = IssueReadBroker.request(c.pid, c.request)
    :ok = IssueReadBroker.decide(c.pid, c.request, :deny)
    assert {:error, :already_decided} = IssueReadBroker.decide(c.pid, c.request, :approve)
    assert {:error, :not_approved} = IssueReadBroker.execute(c.pid, c.request)
    assert {:error, :not_completed} = IssueReadBroker.continue(c.pid, c.request)
  end

  test "foreign caller cannot review, decide, execute or continue", c do
    :ok = IssueReadBroker.request(c.pid, c.request)

    assert {:error, :not_operator} =
             Task.async(fn -> IssueReadBroker.review(c.pid, "req-0001") end) |> Task.await()

    assert {:error, :not_operator} =
             Task.async(fn -> IssueReadBroker.decide(c.pid, c.request, :approve) end)
             |> Task.await()

    assert {:error, :not_operator} =
             Task.async(fn -> IssueReadBroker.execute(c.pid, c.request) end) |> Task.await()

    assert {:error, :not_operator} =
             Task.async(fn -> IssueReadBroker.continue(c.pid, c.request) end) |> Task.await()
  end

  test "replayed, second and out-of-scope requests fail closed", c do
    :ok = IssueReadBroker.request(c.pid, c.request)
    assert {:error, :replayed} = IssueReadBroker.request(c.pid, c.request)

    assert {:error, :session_bound} =
             IssueReadBroker.request(c.pid, %{c.request | "id" => "req-0002"})

    bad = [
      %{c.request | "issue_id" => @other},
      %{c.request | "run" => "run-other"},
      %{c.request | "operation" => "write"},
      %{c.request | "target" => "pr"},
      %{c.request | "expires_at" => System.system_time(:second) + 301},
      %{c.request | "expires_at" => 1},
      Map.put(c.request, "extra", true),
      %{c.request | "reason" => "Bearer secret-value"}
    ]

    for r <- bad, do: assert({:error, :invalid_request} = IssueReadBroker.request(c.pid, r))
    assert {:error, :unknown_request} = IssueReadBroker.review(c.pid, "req-nope")
  end

  test "changed request invalidates approval", c do
    :ok = IssueReadBroker.request(c.pid, c.request)
    :ok = IssueReadBroker.decide(c.pid, c.request, :approve)

    assert {:error, :stale_or_changed} =
             IssueReadBroker.execute(c.pid, %{c.request | "reason" => "changed"})

    assert {:error, :not_approved} = IssueReadBroker.execute(c.pid, c.request)
  end

  test "expiry blocks decision and execution", c do
    r = %{c.request | "expires_at" => System.system_time(:second) + 1}
    :ok = IssueReadBroker.request(c.pid, r)
    Process.sleep(1100)
    assert {:error, :stale_or_changed} = IssueReadBroker.decide(c.pid, r, :approve)
    assert {:error, :stale_or_changed} = IssueReadBroker.execute(c.pid, r)
  end

  test "expiry after approval blocks execution and continuation", c do
    r = %{c.request | "expires_at" => System.system_time(:second) + 1}
    :ok = IssueReadBroker.request(c.pid, r)
    :ok = IssueReadBroker.decide(c.pid, r, :approve)
    Process.sleep(1100)
    assert {:error, :stale_or_changed} = IssueReadBroker.execute(c.pid, r)
    assert {:error, :stale_or_changed} = IssueReadBroker.continue(c.pid, r)
  end

  test "unassigned upstream record is rejected without releasing data", c do
    upstream = %{c.upstream | "assignee_id" => @other}

    root =
      Path.join(System.tmp_dir!(), "broker-read-unassigned-#{System.unique_integer([:positive])}")

    on_exit(fn -> File.rm_rf!(root) end)
    policy = %{c.policy | fetcher: fn _ -> {:ok, upstream} end}
    {:ok, pid} = IssueReadBroker.start_link(root, policy)
    :ok = IssueReadBroker.request(pid, c.request)
    :ok = IssueReadBroker.decide(pid, c.request, :approve)
    assert {:error, :not_assigned} = IssueReadBroker.execute(pid, c.request)
    assert {:error, :not_completed} = IssueReadBroker.continue(pid, c.request)
  end

  test "uncertain upstream outcomes are fenced and not retried", c do
    for fetcher <- [
          fn _ -> {:error, :timeout} end,
          fn _ -> raise "upstream boom" end,
          fn _ -> {:ok, %{"id" => @issue, "assignee_id" => @owner, "state" => "Unknown"}} end
        ] do
      root =
        Path.join(
          System.tmp_dir!(),
          "broker-read-uncertain-#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf!(root) end)
      {:ok, pid} = IssueReadBroker.start_link(root, %{c.policy | fetcher: fetcher})
      :ok = IssueReadBroker.request(pid, c.request)
      :ok = IssueReadBroker.decide(pid, c.request, :approve)
      assert {:error, :reconcile} = IssueReadBroker.execute(pid, c.request)
      assert {:error, :not_approved} = IssueReadBroker.execute(pid, c.request)
      assert File.read!(Path.join(root, "broker-session.jsonl")) =~ "uncertain"
      GenServer.stop(pid)
      assert {:stop, :reconcile} = IssueReadBroker.init({root, c.policy, self()})
    end
  end

  test "uncertain delivery is fenced and non-draft or unreviewed delivery is rejected", c do
    for {deliver, expected} <- [
          {fn _ -> {:error, :uncertain} end, :reconcile},
          {fn _ -> raise "publish boom" end, :reconcile},
          {fn _ ->
             {:ok,
              %{
                "pr_url" => "https://github.com/acme/repo/pull/42",
                "draft" => false,
                "review" => "passed"
              }}
           end, :delivery_rejected},
          {fn _ ->
             {:ok,
              %{
                "pr_url" => "https://github.com/acme/repo/pull/42",
                "draft" => true,
                "review" => "pending"
              }}
           end, :delivery_rejected}
        ] do
      root =
        Path.join(System.tmp_dir!(), "broker-read-deliver-#{System.unique_integer([:positive])}")

      on_exit(fn -> File.rm_rf!(root) end)
      {:ok, pid} = IssueReadBroker.start_link(root, %{c.policy | deliver: deliver})
      :ok = IssueReadBroker.request(pid, c.request)
      :ok = IssueReadBroker.decide(pid, c.request, :approve)
      assert {:ok, _} = IssueReadBroker.execute(pid, c.request)
      assert {:error, ^expected} = IssueReadBroker.continue(pid, c.request)
      assert {:error, :not_completed} = IssueReadBroker.continue(pid, c.request)
      GenServer.stop(pid)
      assert {:stop, :reconcile} = IssueReadBroker.init({root, c.policy, self()})
    end
  end

  test "restart on an existing session root is fenced", c do
    assert {:stop, :reconcile} = IssueReadBroker.init({c.root, c.policy, self()})
  end

  test "linear normalization selects only projected fields and reports errors" do
    decoded = %{
      "data" => %{
        "issue" => %{
          "id" => @issue,
          "identifier" => "AS-83",
          "title" => "T",
          "url" => "https://linear.app/acme/issue/AS-83",
          "assignee" => %{"id" => @owner},
          "state" => %{"name" => "Todo"},
          "description" => "drop me"
        }
      }
    }

    assert {:ok, raw} = IssueReadBroker.normalize_linear(decoded)
    refute Map.has_key?(raw, "description")
    assert raw["state"] == "Todo"

    assert {:error, :uncertain} =
             IssueReadBroker.normalize_linear(%{"errors" => [%{"message" => "x"}]})

    assert {:error, :uncertain} = IssueReadBroker.normalize_linear(%{})
  end
end
