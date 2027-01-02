System.put_env("FACTORY_SERVICE_TEST", "1")
Code.require_file("factory_service.exs", __DIR__)
ExUnit.start()

defmodule FactoryServiceTest do
  use ExUnit.Case, async: true

  @old String.duplicate("a", 40)
  @new String.duplicate("b", 40)
  @third String.duplicate("c", 40)

  # Process-tree cleanup needs ps and pgrep (sysmond); some sandboxes deny
  # both. Skip only there, with the reason, so host runs still enforce it.
  defp process_inspection? do
    try do
      match?(
        {_, 0},
        System.cmd("ps", ["-p", to_string(System.pid()), "-o", "stat="], stderr_to_stdout: true)
      ) and
        match?(
          {_, status} when status in [0, 1],
          System.cmd("pgrep", ["-P", to_string(System.pid())], stderr_to_stdout: true)
        )
    rescue
      _ -> false
    end
  end

  setup do
    root = Path.join(System.tmp_dir!(), "factory-service-#{System.unique_integer([:positive])}")
    File.mkdir!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root, queue: Path.join(root, "queue")}
  end

  test "delivery runs before dispatch only when enabled" do
    root =
      Path.join(System.tmp_dir!(), "factory-deliver-svc-#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(root, "scripts"))
    on_exit(fn -> File.rm_rf!(root) end)
    config = &File.write!(Path.join(root, "service.json"), JSON.encode!(%{auto_deliver: &1}))
    owner = self()

    run = fn result ->
      FactoryService.deliver_then_dispatch(
        root,
        root,
        fn ->
          send(owner, :delivered)
          result.()
        end,
        & &1
      )
    end

    config.(true)
    assert run.(fn -> {"", 0} end) == [{"FACTORY_AUTO_DELIVER", nil}]
    File.write!(Path.join(root, "scripts/factory_deliver.exs"), "")
    config.("true")
    assert run.(fn -> {"", 0} end) == [{"FACTORY_AUTO_DELIVER", nil}]
    refute_received :delivered
    config.(true)
    assert run.(fn -> raise "boom" end) == [{"FACTORY_AUTO_DELIVER", "1"}]
    assert_received :delivered

    assert %{"ok" => false, "output" => "boom"} =
             JSON.decode!(File.read!(Path.join(root, "delivery-status.json")))
  end

  test "cleanup diagnostics, errors and deadline stay separate from queue work", %{root: root} do
    if process_inspection?() do
      run = fn cmd ->
        FactoryService.cleanup_result("/bin/sh", ["-c", cmd], root, "fixture", 500)
      end

      assert [%{"decision" => "hold"}] = run.(~s(echo warning >&2; echo '{"decision":"hold"}'))
      assert %{error: _} = run.("echo invalid")
      assert %{error: _} = run.("exit 1")
      assert %{error: _} = run.("(sleep 1; touch orphan) & wait")
      Process.sleep(800)
      refute File.exists?(Path.join(root, "orphan"))
      assert %{error: _} = FactoryService.cleanup_result(nil, [], root, "fixture", 100)
    end
  end

  test "fresh queue permits first and subsequent dispatch through real cleanup", %{root: root} do
    checkout = Path.dirname(__DIR__)
    File.write!(root <> "/service.json", JSON.encode!(%{cleanup_after_merge: true}))

    for _ <- 1..2 do
      result =
        FactoryService.dispatch_after_cleanup(
          root,
          checkout,
          fn args ->
            FactoryService.cleanup_result(
              System.find_executable("env"),
              [
                "-u",
                "FACTORY_CLEANUP_TEST",
                "HOME=" <> root,
                "elixir",
                "scripts/factory_cleanup.exs" | args
              ],
              checkout,
              "fixture",
              15000
            )
          end,
          fn -> :dispatched end
        )

      assert result == :dispatched
      refute File.exists?(root <> "/cleanup-running")
    end
  end

  test "dispatch survives preview failure but fences uncertain deletion across restarts", %{
    root: root
  } do
    if process_inspection?() do
      File.mkdir!(root <> "/scripts")
      File.touch!(root <> "/scripts/factory_cleanup.exs")

      config = fn enable ->
        File.write!(root <> "/service.json", JSON.encode!(%{cleanup_after_merge: enable}))
      end

      dispatch = fn fun ->
        FactoryService.dispatch_after_cleanup(root, root, fun, fn -> :dispatched end)
      end

      config.(false)
      File.mkdir!(root <> "/cleanup-preview.json")
      assert :dispatched = dispatch.(fn ["--preview-next"] -> [] end)
      config.(true)

      for {exe, key} <- [{"/bin/sh", nil}, {root <> "/missing", "fixture"}] do
        assert :dispatched =
                 dispatch.(fn _ -> FactoryService.cleanup_result(exe, [], root, key, 500) end)

        refute File.exists?(root <> "/cleanup-running")
      end

      assert :dispatched = dispatch.(fn ["--reconcile"] -> [] end)

      assert :dispatched =
               dispatch.(fn _ ->
                 FactoryService.cleanup_result(
                   "/bin/sh",
                   ["-c", "mkdir claim; (sleep 1; touch orphan) & wait"],
                   root,
                   "test",
                   300
                 )
               end)

      assert File.dir?(root <> "/claim")
      Process.sleep(850)
      refute File.exists?(root <> "/orphan")
      assert {"held", _} = dispatch.(fn _ -> %{error: "Cannot enumerate cleanup children"} end)
      assert {"held", _} = dispatch.(fn _ -> flunk("repeated action") end)
      File.rmdir!(root <> "/cleanup-running")
      File.rm!(root <> "/cleanup-results.json")
      File.mkdir!(root <> "/cleanup-results.json")
      assert {"held", _} = dispatch.(fn _ -> [] end)
    end
  end

  defp ops(main) do
    trace = fn step, sha -> send(self(), {step, sha}) end

    %{
      main: fn -> main end,
      ancestor: fn older, newer -> send(self(), {:ancestor, older, newer}) end,
      ci: &trace.(:ci, &1),
      stage: &trace.(:stage, &1),
      validate: &trace.(:validate, &1),
      health: &trace.(:health, &1),
      dispatch: fn sha ->
        trace.(:dispatch, sha)
        {"ready_for_review", "AS-999"}
      end
    }
  end

  test "seed persists, then a healthy update is selected before dispatch", %{root: root, queue: q} do
    ops = ops(@new)
    assert %{sha: @old} = FactoryService.poll!(root, q, ops, {:seed, @old})
    assert_receive {:ancestor, @old, @new}
    refute_receive {:dispatch, _}, 0

    assert %{sha: @new, phase: "ready_for_review", update: %{"result" => "promoted"}} =
             FactoryService.poll!(root, q, ops, :tick)

    assert_receive {:ancestor, @old, @new}
    assert_receive {:ci, @new}
    assert_receive {:stage, @new}
    assert_receive {:validate, @new}
    assert_receive {:health, @new}
    assert_receive {:validate, @new}
    assert_receive {:dispatch, @new}

    assert %{
             current: %{"sha" => @new, "previous" => @old},
             last_dispatch: %{"issue" => "AS-999", "sha" => @new}
           } = FactoryService.status(root, q)
  end

  test "CI and health failures keep the prior release available", %{root: root, queue: q} do
    ops = ops(@new)
    FactoryService.poll!(root, q, ops, {:seed, @old})

    rejected = %{ops | ci: fn _ -> raise "CI pending" end}

    assert %{sha: @old, update: %{"result" => "failed", "error" => "CI pending"}} =
             FactoryService.poll!(root, q, rejected, :tick)

    assert_receive {:dispatch, @old}
    refute_receive {:stage, @new}, 0

    broken = %{ops | health: fn _ -> raise "Health failed" end}

    assert %{sha: @old, update: %{"result" => "failed", "error" => "Health failed"}} =
             FactoryService.poll!(root, q, broken, :tick)

    assert_receive {:dispatch, @old}
    refute_receive {:dispatch, @new}, 0
  end

  test "hold survives a new poll and blocks updates, rollback and dispatch", %{
    root: root,
    queue: q
  } do
    FactoryService.poll!(root, q, ops(@new), {:seed, @old})
    FactoryService.poll!(root, q, ops(@new), :update)
    File.mkdir_p!(Path.join(q, "active"))
    File.write!(Path.join(q, "active/intent.json"), ~s({"issue":"AS-999"}))

    ops = %{ops(@third) | main: fn -> flunk("fetched while held") end}
    assert %{phase: "held"} = FactoryService.poll!(root, q, ops, :tick)
    assert %{phase: "held"} = FactoryService.poll!(root, q, ops, :update)

    assert_raise RuntimeError, ~r/active or unreconciled/, fn ->
      FactoryService.rollback!(root, q, ops)
    end

    assert %{
             queue_held: true,
             queue_intent: %{"issue" => "AS-999"},
             current: %{"sha" => @new}
           } = FactoryService.status(root, q)
  end

  test "pause prevents pickup and rollback quarantines the reverted main", %{root: root, queue: q} do
    ops = ops(@new)
    FactoryService.poll!(root, q, ops, {:seed, @old})
    File.write!(Path.join(root, "paused"), "")
    assert %{phase: "paused"} = FactoryService.poll!(root, q, ops, :tick)
    assert %{sha: @new} = FactoryService.poll!(root, q, ops, :update)
    refute_receive {:dispatch, _}, 0

    assert %{phase: "rolled_back", sha: @old} = FactoryService.rollback!(root, q, ops)
    File.rm!(Path.join(root, "paused"))

    assert %{sha: @old, update: %{"result" => "quarantined"}} =
             FactoryService.poll!(root, q, ops, :tick)

    assert_receive {:dispatch, @old}
    assert %{sha: @third} = FactoryService.poll!(root, q, ops(@third), :tick)
  end
end
