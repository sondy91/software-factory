System.put_env("FACTORY_QUEUE_TEST", "1")
Code.require_file("factory_queue.exs", __DIR__)
ExUnit.start()

defmodule FactoryQueueTest do
  use ExUnit.Case, async: true

  @id "11111111-1111-1111-1111-111111111111"
  @row %{"id" => @id, "issue" => "AS-999", "reasons" => []}

  setup do
    root = Path.join(System.tmp_dir!(), "factory-queue-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  test "preview is read-only, and a successful dispatch remains excluded on later polls", %{
    root: root
  } do
    assert %{candidate: @row, busy: false} = FactoryQueue.preview(root, [@row])
    refute File.exists?(root)

    launch = fn opts ->
      assert opts.queue and opts.repo == "sondy91/software-factory"
      intent = Path.join([root, "dispatches", @id, "intent.json"])
      assert JSON.decode!(File.read!(intent))["run"] == opts.root
    end

    assert {:ready_for_review, "AS-999", _} =
             FactoryQueue.run_once!(root, "/upstream", fn -> [@row] end, launch)

    assert %{candidate: nil, busy: false, skipped: [%{reasons: [reason]}]} =
             FactoryQueue.preview(root, [@row])

    assert reason =~ "Already attempted"

    other_issues =
      for number <- 1..30 do
        suffix = number |> Integer.to_string() |> String.pad_leading(12, "0")

        %{
          "id" => "22222222-2222-2222-2222-#{suffix}",
          "issue" => "AS-#{number}",
          "reasons" => ["Issue must be in Todo.", "Issue needs an opt-in label."]
        }
      end

    assert %{candidate: nil, omitted: 6, skipped: [%{issue: "AS-999"} | _]} =
             FactoryQueue.dry_run(root, other_issues ++ [@row])

    assert :idle =
             FactoryQueue.run_once!(root, "/upstream", fn -> [@row] end, fn _ ->
               flunk("duplicate dispatch")
             end)
  end

  test "a competing runner cannot dispatch work while a launch is active", %{root: root} do
    owner = self()

    task =
      Task.async(fn ->
        FactoryQueue.run_once!(root, "/upstream", fn -> [@row] end, fn _ ->
          send(owner, :started)

          receive do
            :finish -> :ok
          end
        end)
      end)

    assert_receive :started, 3_000

    assert_raise RuntimeError, ~r/active or unreconciled/, fn ->
      FactoryQueue.run_once!(root, "/upstream", fn -> flunk("competing poll") end)
    end

    send(task.pid, :finish)
    assert {:ready_for_review, _, _} = Task.await(task)
  end

  test "a confirmed blocker is recorded without blocking the next issue", %{root: root} do
    next = %{"id" => "22222222-2222-2222-2222-222222222222", "issue" => "AS-998", "reasons" => []}
    discover = fn -> [@row, next] end

    assert {:blocked, "AS-999", _} =
             FactoryQueue.run_once!(root, "/upstream", discover, fn _ -> :blocked end)

    outcome = Path.join([root, "dispatches", @id, "outcome.json"])
    assert JSON.decode!(File.read!(outcome)) == %{"status" => "blocked"}
    assert %{candidate: ^next, busy: false} = FactoryQueue.preview(root, discover.())

    assert {:ready_for_review, "AS-998", _} =
             FactoryQueue.run_once!(root, "/upstream", discover, fn _ -> :ok end)
  end

  test "a blocked notification leads with the worker question and remedy", %{root: root} do
    owner = self()

    launch = fn opts ->
      File.mkdir!(opts.root)

      FactoryOps.write!(Path.join(opts.root, "report.json"), %{
        "status" => "blocked",
        "summary" => "Which database should the migration target?",
        "tests" => "not run",
        "improvement" => "Confirm the target database, then retry."
      })

      :blocked
    end

    hooks = %{notify: fn title, body -> send(owner, {:note, title, body}) end}

    assert {:blocked, "AS-999", _} =
             FactoryQueue.run_once!(root, "/upstream", fn -> [@row] end, launch, hooks)

    assert_received {:note, "AS-999 is parked",
                     "Which database should the migration target? Remedy: Confirm the target database, then retry. Next: factory show AS-999"}
  end

  test "a blocked notification without a report falls back to the generic prompt", %{root: root} do
    owner = self()
    hooks = %{notify: fn title, body -> send(owner, {:note, title, body}) end}

    assert {:blocked, "AS-999", _} =
             FactoryQueue.run_once!(
               root,
               "/upstream",
               fn -> [@row] end,
               fn _ -> :blocked end,
               hooks
             )

    assert_received {:note, "AS-999 is parked", "The worker needs input: factory show AS-999"}
  end

  test "a failed launch preserves evidence and fences later dispatch after restart", %{root: root} do
    assert {:needs_attention, "AS-999", _} =
             FactoryQueue.run_once!(root, "/upstream", fn -> [@row] end, fn _ ->
               raise "interrupted"
             end)

    assert File.regular?(Path.join([root, "active", "intent.json"]))
    outcome = Path.join([root, "dispatches", @id, "outcome.json"])
    assert JSON.decode!(File.read!(outcome)) == %{"status" => "needs_attention"}

    assert_raise RuntimeError, ~r/active or unreconciled/, fn ->
      FactoryQueue.run_once!(root, "/upstream", fn -> flunk("unreconciled poll") end)
    end
  end

  defp fixture(root, opts \\ []) do
    run = Path.join([root, "runs", "AS-999-#{opts[:suffix] || "0123456789abcdef"}"])
    dispatch = Path.join([root, "dispatches", @id])
    File.mkdir_p!(dispatch)
    File.mkdir_p!(Path.join([run, "work", "AS-999"]))

    FactoryOps.write!(Path.join(dispatch, "intent.json"), %{
      "issue_id" => @id,
      "issue" => "AS-999",
      "run" => run,
      "started_at" => "2026-01-01T00:00:00Z"
    })

    FactoryOps.write!(Path.join(dispatch, "outcome.json"), %{
      "status" => opts[:outcome] || "needs_attention"
    })

    FactoryOps.write!(Path.join(run, "run.json"), %{
      "base_sha" => opts[:base] || "base-sha",
      "workspace" => Path.join([run, "work", "AS-999"])
    })

    if opts[:commit],
      do: FactoryOps.write!(Path.join(run, "commit.json"), %{"commit" => "abc123"})

    if opts[:failure],
      do: FactoryOps.write!(Path.join(run, "failure.json"), %{"message" => "boom"})

    run
  end

  defp snapshot,
    do: %{
      "id" => @id,
      "issue" => "AS-999",
      "state" => "In Progress",
      "assignee" => "5d1cde63-c19f-4de7-b168-031ea547bee4",
      "labels" => ["factory-run"],
      "blocked" => false,
      "description" => "Do it.\n\n## Acceptance criteria\n- It works."
    }

  defp clean_opts(
         _run,
         git \\ %{
           "exists" => true,
           "status" => "",
           "diff" => "",
           "head" => "head-sha",
           "commits" => ["head-sha"],
           "base_sha" => "base-sha"
         }
       ),
       do: [
         inspect: fn _, _ -> [] end,
         pr_state: fn _ -> :none end,
         branch_exists: fn _ -> false end,
         remote_base: fn -> "base-sha" end,
         issue: snapshot(),
         git: fn _, _ -> git end
       ]

  test "sweep adopts a committed clean run and adopt! hands a checkpoint to a new worker", %{
    root: root
  } do
    run = fixture(root)
    assert [%{"classification" => "adopt"}] = FactoryQueue.sweep(root, clean_opts(run))

    owner = self()
    acquire = fn _root, id, work -> send(owner, {:acquired, id, work}) end

    launch = fn opts ->
      assert opts.adopted and opts.root == run and
               opts.checkpoint == Path.join(run, "checkpoint.json")

      checkpoint = JSON.decode!(File.read!(opts.checkpoint))
      assert checkpoint["base_sha"] == "base-sha"
      assert checkpoint["acceptance_criteria"] =~ "It works."
      assert checkpoint["local_commits"] == ["head-sha"]
      assert checkpoint["last_outcome"] == "needs_attention"

      FactoryRunState.create!(run, %{
        "issue_id" => @id,
        "issue_key" => "AS-999",
        "repo" => "sondy91/software-factory",
        "base" => "main",
        "base_sha" => String.duplicate("a", 40)
      })

      File.write!(
        Path.join(run, "launch-confirmation.json"),
        JSON.encode!(%{
          "harness" => "codex",
          "model" => "gpt-6.1-terra",
          "provider" => "openai",
          "permission_profile" => "factory",
          "observed_at" => "2027-01-01T00:00:00Z"
        })
      )

      File.write!(Path.join(run, "report.json"), JSON.encode!(%{"status" => "finished"}))
      :ok
    end

    assert {:adopted, "AS-999", ^run, _} =
             FactoryQueue.adopt!(
               root,
               "AS-999",
               clean_opts(run) ++ [acquire_claim: acquire, launch: launch]
             )

    assert_received {:acquired, @id, _}

    {:ok, state} = FactoryRunState.load(run)
    assert length(state["attempts"]) == 1
    assert hd(state["attempts"])["worker"]["assignment"]["model"] == "gpt-6.1-terra"
  end

  test "sweep refuses a live-claim run", %{root: root} do
    run = fixture(root)
    File.mkdir_p!(claim = Path.join([Path.dirname(root), "claims", @id]))
    on_exit(fn -> File.rm_rf!(claim) end)

    assert [%{"classification" => "needs_decision", "reason" => reason}] =
             FactoryQueue.sweep(root, clean_opts(run))

    assert reason =~ "claim"
  end

  test "sweep refuses a dirty run against a moved base and never requeues it", %{root: root} do
    run = fixture(root)

    git = %{
      "exists" => true,
      "status" => " M docs/A.md",
      "diff" => "diff",
      "head" => "head-sha",
      "commits" => [],
      "base_sha" => "base-sha"
    }

    opts = Keyword.put(clean_opts(run, git), :remote_base, fn -> "moved-sha" end)

    assert [%{"classification" => "needs_decision", "reason" => reason}] =
             FactoryQueue.sweep(root, opts)

    assert reason =~ "moved main base"
  end

  test "re-publishing a committed run reuses evidence without a fresh worker", %{root: root} do
    run = fixture(root, commit: true)
    opts = clean_opts(run) ++ [pr_state: fn _ -> :closed end, branch_exists: fn _ -> true end]
    assert [%{"classification" => "republish"}] = FactoryQueue.sweep(root, opts)

    assert {:republished, "AS-999", ^run, %{"commit" => "abc123", "fresh_worker" => false}} =
             FactoryQueue.republish!(root, "AS-999", opts)

    assert File.regular?(Path.join(run, "republish.json"))
  end

  test "sweep requeues an untouched run and parks delivery-started runs", %{root: root} do
    run = fixture(root)

    git = %{
      "exists" => true,
      "status" => "",
      "diff" => "",
      "head" => "base-sha",
      "commits" => [],
      "base_sha" => "base-sha"
    }

    assert [%{"classification" => "requeue"}] = FactoryQueue.sweep(root, clean_opts(run, git))
    FactoryOps.write!(Path.join(run, "delivery.json"), %{"step" => "screen"})
    assert [%{"classification" => "parked"}] = FactoryQueue.sweep(root, clean_opts(run, git))
  end
end
