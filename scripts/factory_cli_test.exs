System.put_env("FACTORY_CLI_TEST", "1")
unless Code.ensure_loaded?(FactoryCLI), do: Code.require_file("factory_cli.exs", __DIR__)
ExUnit.start()

defmodule FactoryCLITest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO

  @row %{"id" => "44444444-4444-4444-4444-444444444444", "issue" => "AS-991", "reasons" => []}

  setup do
    base = Path.join(System.tmp_dir!(), "factory-cli-#{System.unique_integer([:positive])}")
    service = Path.join(base, "service")
    File.mkdir_p!(service)
    on_exit(fn -> File.rm_rf!(base) end)

    %{
      ctx: %{queue: Path.join(base, "queue"), service: service, config: %{}, ask: fn _ -> "n" end}
    }
  end

  defp cli(ctx, args), do: capture_io(fn -> FactoryCLI.main(args, ctx) end)

  test "help lists every command and unknown input is rejected", %{ctx: ctx} do
    help = cli(ctx, [])

    for command <-
          ~w(status doctor queue check run runs show logs pause resume release retry publish),
        do: assert(help =~ command)

    assert_raise RuntimeError, ~r/Unknown command/, fn -> FactoryCLI.main(["merge"], ctx) end
    assert_raise RuntimeError, ~r/AS-123/, fn -> FactoryCLI.main(["show", "../x"], ctx) end
  end

  test "top-level help lists commands and examples without touching the service", %{ctx: ctx} do
    for args <- [[], ["help"], ["--help"], ["-h"]] do
      help = cli(ctx, args)
      assert help =~ "factory status" and help =~ "factory run AS-123"
      assert help =~ "automatic pickup" and help =~ "once a minute"
      assert help =~ "performs no factory actions"
    end

    refute File.exists?(Path.join(ctx.service, "paused"))
  end

  test "every subcommand supports --help with purpose, arguments, and flags", %{ctx: ctx} do
    for command <-
          ~w(status doctor queue check run runs show logs publish retry adopt release pause resume models help) do
      help = cli(ctx, [command, "--help"])
      assert help =~ "Usage: factory #{command}", command
      assert help =~ "Purpose:", command
      assert help =~ "Arguments:", command
      assert help =~ "Flags:", command
    end

    assert cli(ctx, ["help", "status"]) =~ "When idle"
    assert cli(ctx, ["help", "status"]) =~ "worker is active"
    assert cli(ctx, ["run", "--help"]) =~ "immediate"
    assert cli(ctx, ["run", "--help"]) =~ "Automatic pickup"
    assert cli(ctx, ["models", "trial", "--help"]) =~ "Usage: factory models trial"
    assert cli(ctx, ["models", "--help"]) =~ "Usage: factory models"
    assert cli(ctx, ["release", "--help"]) =~ "--stale-claim"
    assert cli(ctx, ["adopt", "--help"]) =~ "checkpoint"
    assert cli(ctx, ["publish", "--help"]) =~ "--message"
    refute File.exists?(Path.join(ctx.service, "paused"))
  end

  test "unknown commands and help topics are rejected", %{ctx: ctx} do
    assert_raise RuntimeError, ~r/Unknown command/, fn ->
      FactoryCLI.main(["bogus", "--help"], ctx)
    end

    assert_raise RuntimeError, ~r/Unknown command/, fn ->
      FactoryCLI.main(["help", "bogus"], ctx)
    end
  end

  test "pause and resume toggle the service flag", %{ctx: ctx} do
    assert cli(ctx, ["pause"]) =~ "Paused"
    assert cli(ctx, ["status"]) =~ "paused"
    assert cli(ctx, ["resume"]) =~ "Resumed"
    refute File.exists?(Path.join(ctx.service, "paused"))
  end

  test "a held run is explained and released", %{ctx: ctx} do
    assert cli(ctx, ["runs"]) =~ "No runs"

    {:needs_attention, _, run} =
      FactoryQueue.run_once!(ctx.queue, "/u", fn -> [@row] end, fn _ -> raise "disk on fire" end)

    status = cli(ctx, ["status"])
    assert status =~ "HELD on AS-991" and status =~ "disk on fire" and status =~ "factory release"
    assert cli(ctx, ["runs"]) =~ "failed"
    assert cli(ctx, ["show", "AS-991"]) =~ "disk on fire"
    assert cli(ctx, ["logs", "AS-991"]) =~ "No logs yet"
    File.mkdir_p!(run)
    File.write!(Path.join(run, "controller-output.log"), "controller said hi\n")
    assert cli(ctx, ["logs", "AS-991"]) =~ "controller said hi"

    intent = Path.join([ctx.queue, "active", "intent.json"])
    FactoryOps.write!(intent, Map.put(FactoryOps.read(intent), "runner_pid", "999999"))
    assert cli(ctx, ["release"]) =~ "Released the hold on AS-991"
  end

  test "issue titles appear beside identifiers", %{ctx: ctx} do
    row = Map.put(@row, "title", "Add a\nglossary")
    owner = self()

    launch = fn _ ->
      assert cli(ctx, ["status"]) =~ "running AS-991 (Add a glossary)"
      raise "stop"
    end

    hooks = %{notify: fn _, body -> send(owner, {:note, body}) end}
    FactoryQueue.run_once!(ctx.queue, "/u", fn -> [row] end, launch, hooks)
    assert_received {:note, "Add a glossary. " <> _}
    assert cli(ctx, ["status"]) =~ "Latest     AS-991 (Add a glossary) failed"
    assert cli(ctx, ["runs"]) =~ ~r/AS-991 +Add a glossary +\d{4}/
    assert cli(ctx, ["show", "AS-991"]) =~ "Title      Add a glossary"
    assert FactoryOps.title(String.duplicate("a", 80), 10) == "aaaaaaa..."
  end

  test "older runs look up their titles once", %{ctx: ctx} do
    FactoryQueue.run_once!(ctx.queue, "/u", fn -> [@row] end, fn _ -> :ok end)
    assert cli(ctx, ["status"]) =~ "AS-991 ready to publish"
    id = @row["id"]
    lookup = Map.put(ctx, :titles, fn [^id] -> %{"AS-991" => "Older work"} end)
    assert cli(lookup, ["runs"]) =~ "Older work"
    again = Map.put(ctx, :titles, fn _ -> flunk("looked up again") end)
    assert cli(again, ["show", "AS-991"]) =~ "Older work"
  end

  test "commit messages follow the changed files" do
    assert FactoryCLI.default_message(
             "diff --git a/docs/A.md b/docs/A.md\n",
             "AS-1",
             "Add a Glossary!"
           ) ==
             "docs: add a glossary"

    assert FactoryCLI.default_message("diff --git a/x.exs b/x.exs\n", "AS-1", "Fix crash") ==
             "fix: fix crash"

    assert FactoryCLI.default_message("", "AS-1", "") == "feat: apply as-1"
  end

  test "publish preview counts the changed files" do
    assert FactoryCLI.changed_files("diff --git a/docs/A.md b/docs/A.md\n") == "1 file changed"

    assert FactoryCLI.changed_files("diff --git a/a.md b/a.md\ndiff --git a/b.md b/b.md\n") ==
             "2 files changed"
  end
end
