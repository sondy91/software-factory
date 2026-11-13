Code.require_file("scoped_access.exs", __DIR__)
ExUnit.start()

defmodule ScopedAccessTest do
  use ExUnit.Case, async: true

  setup do
    root = Path.join(System.tmp_dir!(), "access-#{System.unique_integer([:positive])}")
    {:ok, pid} = ScopedAccess.start_link("run-74", root)
    on_exit(fn -> File.rm_rf!(root) end)

    r = %{
      id: "request-1",
      run: "run-74",
      resource: "receipt",
      operation: "create",
      reason: "local access problem",
      evidence: "private worker evidence",
      expires_at: System.system_time(:second) + 120,
      scope: %{content: "approved local operation\n", max_uses: 1}
    }

    %{pid: pid, root: root, r: r}
  end

  test "operator sees exact evidence; pending defaults to deny; approval permits one fixed write",
       c do
    assert :ok = ScopedAccess.request(c.pid, c.r)
    assert {:ok, %{request: r, verdict: :pending}} = ScopedAccess.review(c.pid, c.r.id)
    assert r == c.r
    assert {:error, :not_approved} = ScopedAccess.execute(c.pid, c.r)
    refute File.exists?(Path.join(c.root, "receipt"))
    assert :ok = ScopedAccess.decide(c.pid, c.r, :approve)
    assert :ok = ScopedAccess.execute(c.pid, c.r)
    assert File.read!(Path.join(c.root, "receipt")) == c.r.scope.content
    assert {:error, :not_approved} = ScopedAccess.execute(c.pid, c.r)
    assert {:error, :replayed} = ScopedAccess.request(c.pid, c.r)
    audit = File.read!(Path.join(c.root, "decisions.jsonl"))
    refute audit =~ c.r.evidence
    refute audit =~ c.r.reason
    assert audit =~ "completed"
    records = audit |> String.split("\n", trim: true) |> Enum.map(&JSON.decode!/1)
    assert length(Enum.uniq(Enum.map(records, & &1["binding"]))) == 1
  end

  test "existing session root is fenced and expiry blocks decisions", c do
    assert {:stop, :invalid_or_existing_session} = ScopedAccess.init({"run-74", c.root})
    r = %{c.r | expires_at: System.system_time(:second) + 1}
    :ok = ScopedAccess.request(c.pid, r)
    Process.sleep(1100)
    assert {:error, :stale_or_changed} = ScopedAccess.decide(c.pid, r, :approve)
    refute File.exists?(Path.join(c.root, "receipt"))
  end

  test "explicit denial cannot be replaced or executed", c do
    :ok = ScopedAccess.request(c.pid, c.r)
    assert :ok = ScopedAccess.decide(c.pid, c.r, :deny)
    assert {:error, :already_decided} = ScopedAccess.decide(c.pid, c.r, :approve)
    assert {:error, :not_approved} = ScopedAccess.execute(c.pid, c.r)
    assert File.read!(Path.join(c.root, "decisions.jsonl")) =~ "deny"
  end

  test "malformed, expired and out of scope proposals fail closed", c do
    bad = [
      nil,
      %{},
      Map.put(c.r, :extra, true),
      %{c.r | run: "other"},
      %{c.r | resource: "../receipt"},
      %{c.r | operation: "delete"},
      %{c.r | expires_at: 0},
      %{c.r | expires_at: System.system_time(:second) + 301},
      %{c.r | scope: %{max_uses: 2}},
      %{c.r | evidence: 42}
    ]

    for r <- bad, do: assert({:error, :invalid_request} = ScopedAccess.request(c.pid, r))
    refute File.exists?(Path.join(c.root, "receipt"))
    assert {:error, :invalid_decision} = ScopedAccess.decide(c.pid, c.r, "approve")
    assert {:error, :unknown_request} = ScopedAccess.execute(c.pid, c.r)
  end

  test "every changed input invalidates the original approval", c do
    for key <- Map.keys(c.r) -- [:id] do
      r = %{c.r | id: Atom.to_string(key)}
      :ok = ScopedAccess.request(c.pid, r)
      :ok = ScopedAccess.decide(c.pid, r, :approve)
      assert {:error, :stale_or_changed} = ScopedAccess.execute(c.pid, Map.put(r, key, nil))
      assert {:error, :not_approved} = ScopedAccess.execute(c.pid, r)
    end

    refute File.exists?(Path.join(c.root, "receipt"))
  end

  test "expiry after approval invalidates execution", c do
    r = %{c.r | expires_at: System.system_time(:second) + 1}
    :ok = ScopedAccess.request(c.pid, r)
    :ok = ScopedAccess.decide(c.pid, r, :approve)
    Process.sleep(1100)
    assert {:error, :stale_or_changed} = ScopedAccess.execute(c.pid, r)
  end

  test "concurrent execution has one winner and existing target requires reconciliation", c do
    :ok = ScopedAccess.request(c.pid, c.r)
    :ok = ScopedAccess.decide(c.pid, c.r, :approve)

    results =
      1..8 |> Task.async_stream(fn _ -> ScopedAccess.execute(c.pid, c.r) end) |> Enum.to_list()

    assert Enum.count(results, &(&1 == {:ok, :ok})) == 1
    r = %{c.r | id: "second"}
    :ok = ScopedAccess.request(c.pid, r)
    :ok = ScopedAccess.decide(c.pid, r, :approve)
    assert {:error, :reconcile} = ScopedAccess.execute(c.pid, r)
    assert {:error, :not_approved} = ScopedAccess.execute(c.pid, r)
    assert File.read!(Path.join(c.root, "receipt")) == c.r.scope.content
  end
end
