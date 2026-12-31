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

    assert help =~ "--version"
    assert cli(ctx, ["--help"]) =~ "--version"
    assert cli(ctx, ["version", "--help"]) =~ "Usage: factory --version"
    assert cli(ctx, ["help", "version"]) =~ "no active release"

    assert_raise RuntimeError, ~r/Unknown command/, fn -> FactoryCLI.main(["merge"], ctx) end
    assert_raise RuntimeError, ~r/AS-123/, fn -> FactoryCLI.main(["show", "../x"], ctx) end
  end

  test "version reports full and short executing SHA and a matching service release", %{ctx: ctx} do
    executing = String.duplicate("a", 40)
    previous = String.duplicate("b", 40)

    FactoryOps.write!(
      Path.join(ctx.service, "current.json"),
      %{"sha" => executing, "previous" => previous}
    )

    ctx = Map.put(ctx, :executing_sha, executing)

    for args <- [["--version"], ["-v"], ["version"]] do
      output = cli(ctx, args)
      assert output =~ executing
      assert output =~ String.slice(executing, 0, 8)
      assert output =~ "Service release: #{executing} (#{String.slice(executing, 0, 8)})"
      assert output =~ previous
      assert output =~ "matches the active service release"
    end
  end

  test "version flags a mismatch with the active service release", %{ctx: ctx} do
    executing = String.duplicate("c", 40)
    active = String.duplicate("d", 40)

    FactoryOps.write!(
      Path.join(ctx.service, "current.json"),
      %{"sha" => active, "previous" => String.duplicate("e", 40)}
    )

    output = cli(Map.put(ctx, :executing_sha, executing), ["--version"])
    assert output =~ executing
    assert output =~ active
    assert output =~ "does not match the active service release"
  end

  test "version works with no current.json and reports no active release", %{ctx: ctx} do
    executing = String.duplicate("f", 40)
    output = cli(Map.put(ctx, :executing_sha, executing), ["--version"])
    assert output =~ executing
    assert output =~ String.slice(executing, 0, 8)
    assert output =~ "no active release recorded"
    assert output =~ "not installed"
  end

  test "version rejects extra arguments", %{ctx: ctx} do
    for args <- [["--version", "extra"], ["-v", "extra"], ["version", "extra"]] do
      assert_raise RuntimeError, ~r/takes no arguments/, fn -> FactoryCLI.main(args, ctx) end
    end
  end

  test "status shows full release, previous, and last update result", %{ctx: ctx} do
    active = String.duplicate("1", 40)
    previous = String.duplicate("2", 40)

    FactoryOps.write!(
      Path.join(ctx.service, "current.json"),
      %{"sha" => active, "previous" => previous}
    )

    FactoryOps.write!(
      Path.join(ctx.service, "status.json"),
      %{
        "phase" => "idle",
        "time" => "2026-01-02T03:04:05Z",
        "update" => %{"result" => "promoted", "target" => active}
      }
    )

    status = cli(%{ctx | config: %{"x" => 1}}, ["status"])
    assert status =~ active
    assert status =~ String.slice(active, 0, 8)
    assert status =~ previous
    assert status =~ "promoted"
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

  test "colour is off when piped, dumb, or NO_COLOR is set", %{ctx: ctx} do
    refute FactoryCLI.styled?(%{"TERM" => "xterm"}, false)
    assert FactoryCLI.styled?(%{"TERM" => "xterm"}, true)
    refute FactoryCLI.styled?(%{"TERM" => "dumb"}, true)
    refute FactoryCLI.styled?(%{"TERM" => "xterm", "NO_COLOR" => ""}, true)
    refute FactoryCLI.styled?(%{"TERM" => "xterm", "NO_COLOR" => "1"}, true)
    assert FactoryCLI.color_enabled?(Map.put(ctx, :color, true))
    refute FactoryCLI.color_enabled?(Map.put(ctx, :color, false))
    assert FactoryCLI.paint("x", "32", false) == "x"
    assert FactoryCLI.paint("x", "32", true) =~ "\e[32mx\e[0m"
    assert FactoryCLI.colored_state("failed", false) == "failed"
    assert FactoryCLI.colored_state("running", true) =~ "\e[36mrunning\e[0m"
    assert FactoryCLI.section_header("Service", false) == "## Service"
  end

  test "progress bars and aligned tables keep plain text", %{ctx: ctx} do
    assert FactoryCLI.progress_bar(0) == "░░░░░░░░░░░░░░░░░░░░ 0%"
    assert FactoryCLI.progress_bar(50) == "██████████░░░░░░░░░░ 50%"
    assert FactoryCLI.progress_bar(150) == "████████████████████ 100%"
    assert FactoryCLI.progress_bar(-5) == "░░░░░░░░░░░░░░░░░░░░ 0%"

    table =
      FactoryCLI.aligned_table([
        {"AS-1", "Short", "running"},
        {"AS-22", "Longer title", "failed"}
      ])

    assert table =~ "ISSUE"
    assert table =~ ~r/AS-1\s+Short\s+running/
    assert table =~ ~r/AS-22\s+Longer title\s+failed/
    # Colour off: captured status output has no escape sequences.
    refute cli(Map.put(ctx, :color, false), ["status"]) =~ "\e["
    assert cli(Map.put(ctx, :color, false), ["status"]) =~ "## Service"
    assert cli(Map.put(ctx, :color, false), ["status"]) =~ "## Usage"
    assert cli(Map.put(ctx, :color, false), ["status"]) =~ "## Delivery"
  end

  test "spin runs the function and stays quiet when disabled" do
    assert FactoryCLI.spin(false, "Working", fn -> :done end) == :done
    out = capture_io(fn -> FactoryCLI.spin(false, "Working", fn -> IO.puts("inside") end) end)
    assert out == "inside\n"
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
