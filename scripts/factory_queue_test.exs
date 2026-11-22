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
end
