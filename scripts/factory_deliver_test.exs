System.put_env("FACTORY_DELIVER_TEST", "1")
unless Code.ensure_loaded?(FactoryDeliver), do: Code.require_file("factory_deliver.exs", __DIR__)
ExUnit.start()

defmodule FactoryDeliverTest do
  use ExUnit.Case, async: true

  @id "55555555-5555-5555-5555-555555555555"
  @other "66666666-6666-6666-6666-666666666666"

  setup do
    base = Path.join(System.tmp_dir!(), "factory-deliver-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(base) end)
    queue = Path.join(base, "queue")
    %{queue: queue, run: finish(queue, @id, "AS-1")}
  end

  defp row(id, issue), do: %{"id" => id, "issue" => issue, "reasons" => []}

  defp finish(queue, id, issue, hooks \\ %{deliver: true}) do
    {:ready_for_review, _, run} =
      FactoryQueue.run_once!(
        queue,
        "/u",
        fn -> [row(id, issue)] end,
        &File.mkdir!(&1.root),
        hooks
      )

    run
  end

  defp ops(overrides \\ %{}) do
    owner = self()
    note = fn step, value -> tap(value, fn _ -> send(owner, {:step, step}) end) end

    Map.merge(
      %{
        screen: fn _ -> note.(:screen, {"digest", "docs: x"}) end,
        commit: fn _, "digest", "docs: x" -> note.(:commit, "sha") end,
        publish: fn _, evidence ->
          assert evidence =~ "ADR 0007"
          note.(:publish, "https://github.com/o/r/pull/1")
        end,
        ci: fn _ -> :passed end,
        review_wait: fn -> false end,
        review: fn _ -> note.(:review, %{"decision" => "pass", "approval" => "ok"}) end,
        post: fn run, "ok" -> note.(:post, FactoryDeliver.read(run)["decision"]) end,
        promote: fn _ -> note.(:promote, :synced) end,
        notify: fn title, body -> send(owner, {:note, title, body}) end
      },
      overrides
    )
  end

  defp ticks(queue, ops, n), do: for(_ <- 1..n, do: FactoryDeliver.tick(queue, ops))

  test "a passing run advances one step per tick and leaves the outcome alone", c do
    outcome = Path.join([c.queue, "dispatches", @id, "outcome.json"])
    before = File.read!(outcome)
    assert [{_, %{"step" => "commit"}}] = FactoryDeliver.tick(c.queue, ops())
    ticks(c.queue, ops(), 10)
    assert %{"step" => "done", "decision" => "pass"} = FactoryDeliver.read(c.run)

    for step <- [:screen, :commit, :publish, :review, :post, :promote],
        do: assert_received({:step, ^step})

    refute_received {:step, _}
    assert_received {:note, "AS-1 is ready for review", _}
    assert File.read!(outcome) == before
  end

  test "runs finished without the opt-in are ignored", c do
    run = finish(c.queue, @other, "AS-2", %{})
    ticks(c.queue, ops(), 2)
    assert FactoryDeliver.read(run) == nil
  end

  test "CI is awaited across ticks and a failure parks only that run", c do
    other = finish(c.queue, @other, "AS-2")
    ticks(c.queue, ops(%{ci: fn _ -> :pending end}), 6)
    assert %{"step" => "ci"} = FactoryDeliver.read(c.run)

    flaky = ops(%{ci: fn _ -> raise "gh failed (exit 1); reconcile" end})
    ticks(c.queue, flaky, 2)
    assert %{"step" => "ci", "errors" => 2} = FactoryDeliver.read(c.run)

    run = c.run
    ticks(c.queue, ops(%{ci: fn dir -> if dir == run, do: :failed, else: :passed end}), 8)
    assert %{"step" => "parked", "reason" => "CI failed"} = FactoryDeliver.read(c.run)
    assert %{"step" => "done"} = FactoryDeliver.read(other)
    refute File.exists?(Path.join(c.queue, "active"))
  end

  test "repair and hold verdicts are posted and never promoted", c do
    for decision <- ["repair", "hold"] do
      FactoryDeliver.adopt!(c.run, "AS-1", "url")
      review = fn _ -> %{"decision" => decision, "approval" => "ok"} end
      ticks(c.queue, ops(%{review: review}), 6)
      assert %{"step" => "parked", "reason" => reason} = FactoryDeliver.read(c.run)
      assert reason =~ decision
      assert_received {:step, :post}
      refute_received {:step, :promote}
    end
  end

  test "flagged diffs, moved bases, uncertain writes and interruptions park", c do
    cases = [
      %{screen: fn _ -> raise "Needs manual review" end},
      %{publish: fn _ -> raise "gh failed (exit 1)" end},
      %{ci: fn _ -> raise "Remote base has changed" end},
      %{post: fn _, _ -> raise "Uncertain Linear receipt" end},
      %{promote: fn _ -> :pending end}
    ]

    for override <- cases do
      FactoryOps.write!(Path.join(c.run, "delivery.json"), %{
        "issue" => "AS-1",
        "step" => "screen"
      })

      ticks(c.queue, ops(override), 10)
      assert %{"step" => "parked"} = FactoryDeliver.read(c.run)
      assert_received {:note, "AS-1 is parked", body}
      assert body =~ "Next: factory show AS-1"
    end

    refute_received {:step, :promote}

    FactoryOps.write!(Path.join(c.run, "delivery.json"), %{
      "issue" => "AS-1",
      "step" => "publish",
      "inflight" => "publish"
    })

    File.write!(Path.join(c.queue, "delivery.lock"), "999999")
    assert [{_, %{"step" => "parked", "reason" => reason}}] = FactoryDeliver.tick(c.queue, ops())
    assert reason =~ "interrupted"
  end

  test "review waits while the reviewer is deferred, and a live lock blocks a second tick", c do
    ticks(c.queue, ops(%{review_wait: fn -> true end}), 6)
    assert %{"step" => "review"} = d = FactoryDeliver.read(c.run)
    refute d["inflight"]
    File.write!(Path.join(c.queue, "delivery.lock"), System.pid())
    assert FactoryDeliver.tick(c.queue, ops()) == []
  end

  test "dispatch stops at three open or pending factory PRs", c do
    rows = [row(@other, "AS-2")]
    assert FactoryQueue.limit(rows, c.queue, fn -> 1 end) == rows
    assert [%{"reasons" => [reason]}] = FactoryQueue.limit(rows, c.queue, fn -> 2 end)
    assert reason =~ "Three factory PRs"
    assert [%{"reasons" => [_]}] = FactoryQueue.limit(rows, c.queue, fn -> raise "down" end)
    done = [row(@id, "AS-1")]
    assert FactoryQueue.limit(done, c.queue, fn -> flunk("no lookup needed") end) == done
  end
end
