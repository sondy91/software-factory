Code.require_file("factory_run_state.exs", __DIR__)
ExUnit.start()

defmodule FactoryRunStateTest do
  use ExUnit.Case

  @base String.duplicate("a", 40)
  @id "11111111-1111-1111-1111-111111111111"
  @record %{
    "issue_id" => @id,
    "issue_key" => "AS-82",
    "repo" => "sondy91/software-factory",
    "base" => "main",
    "base_sha" => @base
  }

  setup do
    dir = Path.join(System.tmp_dir!(), "run-state-#{Base.encode16(:crypto.strong_rand_bytes(6))}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir}
  end

  defp fresh(dir, opts \\ []), do: FactoryRunState.create!(dir, @record, opts)

  test "create writes a claimed schema-v1 state and refuses overwrite", %{dir: dir} do
    state = fresh(dir, claim_id: "claim-1")

    assert state["schema_version"] == 1 and state["status"] == "claimed" and
             state["attempts"] == []

    assert {:ok, ^state} = FactoryRunState.load(dir)
    assert_raise RuntimeError, fn -> fresh(dir) end
  end

  test "attempts are monotonic, fenced by claim, and reject a moved base", %{dir: dir} do
    state = fresh(dir, claim_id: "claim-1")

    assert {:ok, state} =
             FactoryRunState.record_attempt(state, %{"base_sha" => @base, "harness" => "codex"},
               claim_id: "claim-1"
             )

    assert hd(state["attempts"])["attempt"] == 1 and state["status"] == "running"

    assert {:error, :stale_claim} =
             FactoryRunState.record_attempt(state, %{"base_sha" => @base}, claim_id: "claim-2")

    assert {:error, :base_mismatch} =
             FactoryRunState.record_attempt(state, %{"base_sha" => String.duplicate("b", 40)})
  end

  test "an open attempt must be reconciled before another is recorded", %{dir: dir} do
    {:ok, state} = fresh(dir) |> then(&FactoryRunState.record_attempt(&1, %{"base_sha" => @base}))
    assert {:error, :attempt_open} = FactoryRunState.record_attempt(state, %{"base_sha" => @base})

    {:ok, reconciled} =
      FactoryRunState.reconcile(state, %{
        "pr_state" => "none",
        "linear_status" => "In Progress",
        "base_sha" => @base,
        "worker_outcome" => nil
      })

    assert reconciled["status"] == "interrupted"

    assert {:error, :attempt_open} =
             FactoryRunState.record_attempt(reconciled, %{"base_sha" => @base})

    assert {:ok, closed} = FactoryRunState.finish_attempt(reconciled, "interrupted")
    assert {:ok, _next} = FactoryRunState.record_attempt(closed, %{"base_sha" => @base})
  end

  test "interrupted worker: finish_attempt preserves the attempt and allows a new one", %{
    dir: dir
  } do
    {:ok, state} = fresh(dir) |> then(&FactoryRunState.record_attempt(&1, %{"base_sha" => @base}))
    assert {:ok, state} = FactoryRunState.finish_attempt(state, "interrupted")
    assert state["status"] == "interrupted" and hd(state["attempts"])["status"] == "interrupted"
    assert {:ok, state} = FactoryRunState.record_attempt(state, %{"base_sha" => @base})

    assert length(state["attempts"]) == 2 and
             state["attempts"] |> List.last() |> Map.fetch!("attempt") == 2
  end

  test "finishing an attempt rejects a stale claim without modifying state", %{dir: dir} do
    state = fresh(dir, claim_id: "claim-1")

    {:ok, running} =
      FactoryRunState.record_attempt(state, %{"base_sha" => @base}, claim_id: "claim-1")

    assert {:error, :stale_claim} =
             FactoryRunState.finish_attempt(running, "finished", claim_id: "claim-2")

    assert {:ok, finished} =
             FactoryRunState.finish_attempt(running, "finished", claim_id: "claim-1")

    assert finished["status"] == "delivering"
  end

  test "invalid transitions are rejected and finished attempts deliver", %{dir: dir} do
    state = fresh(dir)
    assert {:error, :invalid_transition} = FactoryRunState.transition(state, "review_ready")
    {:ok, state} = FactoryRunState.record_attempt(state, %{"base_sha" => @base})
    assert {:ok, state} = FactoryRunState.finish_attempt(state, "finished")
    assert state["status"] == "delivering"
    assert {:ok, state} = FactoryRunState.transition(state, "review_ready")
    assert state["status"] == "review_ready"
  end

  test "pending external write reconciles to uncertain and is never re-recorded", %{dir: dir} do
    {:ok, state} = FactoryRunState.begin_external_write(fresh(dir), "publish:1", "publish")

    assert {:error, :already_recorded} =
             FactoryRunState.begin_external_write(state, "publish:1", "publish")

    assert {:ok, state} =
             FactoryRunState.reconcile(state, %{
               "pr_state" => "open",
               "linear_status" => "In Review",
               "base_sha" => @base
             })

    assert state["status"] == "uncertain"

    assert {:ok, state} =
             FactoryRunState.complete_external_write(state, "publish:1", %{
               "outcome" => "published",
               "pr" => 42
             })

    assert {:ok, state} =
             FactoryRunState.reconcile(state, %{
               "pr_state" => "open",
               "linear_status" => "In Review",
               "base_sha" => @base
             })

    assert state["status"] == "review_ready"
  end

  test "reconciliation: moved base, unknown outcome, stale claim, and closed PR", %{dir: dir} do
    state = fresh(dir, claim_id: "claim-1")

    assert {:ok, moved} =
             FactoryRunState.reconcile(state, %{
               "base_sha" => String.duplicate("c", 40),
               "pr_state" => "open",
               "linear_status" => "In Review"
             })

    assert moved["status"] == "uncertain"

    assert {:ok, unknown} = FactoryRunState.reconcile(state, %{})
    assert unknown["status"] == "uncertain"

    assert {:error, :stale_claim} =
             FactoryRunState.reconcile(state, %{
               "claim_id" => "other",
               "pr_state" => "open",
               "linear_status" => "In Review"
             })

    assert {:ok, closed} =
             FactoryRunState.reconcile(state, %{
               "pr_state" => "closed",
               "linear_status" => "Done",
               "base_sha" => @base
             })

    assert closed["status"] == "parked"
  end

  test "reconciliation marks a running attempt with no outcome as interrupted", %{dir: dir} do
    {:ok, state} = fresh(dir) |> then(&FactoryRunState.record_attempt(&1, %{"base_sha" => @base}))

    assert {:ok, state} =
             FactoryRunState.reconcile(state, %{
               "pr_state" => "none",
               "linear_status" => "In Progress",
               "base_sha" => @base,
               "worker_outcome" => nil
             })

    assert state["status"] == "interrupted"
  end

  test "legacy migration is idempotent and maps missing reports to interrupted", %{dir: dir} do
    File.write!(Path.join(dir, "run.json"), JSON.encode!(@record))
    migrated = FactoryRunState.migrate!(dir)

    assert migrated["status"] == "interrupted" and
             migrated["migration"] == "legacy_run_json_no_attempt"

    assert FactoryRunState.migrate!(dir) == migrated

    File.write!(
      Path.join(dir, "report.json"),
      JSON.encode!(%{"issue" => "AS-82", "status" => "ready", "summary" => "done"})
    )

    other =
      Path.join(
        System.tmp_dir!(),
        "run-state-legacy-#{Base.encode16(:crypto.strong_rand_bytes(6))}"
      )

    File.mkdir_p!(other)
    on_exit(fn -> File.rm_rf!(other) end)
    File.write!(Path.join(other, "run.json"), JSON.encode!(@record))

    File.write!(
      Path.join(other, "report.json"),
      JSON.encode!(%{"issue" => "AS-82", "status" => "ready", "summary" => "done"})
    )

    assert FactoryRunState.migrate!(other)["status"] == "uncertain"
  end

  test "save! writes mode 0600 and load rejects corrupt state", %{dir: dir} do
    fresh(dir)
    assert Bitwise.band(File.stat!(Path.join(dir, "run-state.json")).mode, 0o777) == 0o600
    File.write!(Path.join(dir, "run-state.json"), "{bad")
    assert FactoryRunState.load(dir) == :error
  end
end
