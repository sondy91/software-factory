ExUnit.start()

defmodule FactoryClaimTest do
  use ExUnit.Case, async: false
  @script Path.join(__DIR__, "factory_claim.sh")
  @issue "11111111-1111-1111-1111-111111111111"

  setup do
    root = Path.join(System.tmp_dir!(), "claim-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  test "one claim spans distinct work roots and releases only for its owner", c do
    assert {_, 0} = shell("factory_claim_acquire \"$1\" \"$2\" /first 123", [c.root, @issue])

    assert {output, 1} =
             shell("factory_claim_acquire \"$1\" \"$2\" /second 456", [c.root, @issue])

    assert output =~ "already claimed"
    assert File.read!(Path.join([c.root, @issue, "work-root"])) == "/first\n"
    assert {_, 1} = shell("factory_claim_release \"$1/$2\" 456", [c.root, @issue])
    assert {_, 0} = shell("factory_claim_release \"$1/$2\" 123", [c.root, @issue])
    assert {_, 0} = shell("factory_claim_acquire \"$1\" \"$2\" /second 456", [c.root, @issue])
  end

  test "concurrent starts have exactly one winner", c do
    script = """
    factory_claim_acquire "$1" "$2" /one 111 >/dev/null 2>&1 & a=$!
    factory_claim_acquire "$1" "$2" /two 222 >/dev/null 2>&1 & b=$!
    wait "$a"; first=$?
    wait "$b"; second=$?
    printf '%s %s' "$first" "$second"
    """

    {output, 0} = shell(script, [c.root, @issue])
    assert output in ["0 1", "1 0"]
  end

  test "interrupted and partial claims require explicit reconciliation", c do
    assert {_, 0} =
             shell("factory_claim_acquire \"$1\" \"$2\" /interrupted 99999999", [c.root, @issue])

    assert {_, 1} = shell("factory_claim_acquire \"$1\" \"$2\" /retry 1", [c.root, @issue])

    assert {_, 0} =
             shell("factory_claim_reconcile \"$1\" \"$2\" 'verified processes stopped'", [
               c.root,
               @issue
             ])

    assert [_] = Path.wildcard(Path.join([c.root, "archive", "*", "claim", "work-root"]))
    assert {_, 0} = shell("factory_claim_acquire \"$1\" \"$2\" /retry 1", [c.root, @issue])
  end

  test "reconciliation refuses a live owner", c do
    command =
      "factory_claim_acquire \"$1\" \"$2\" /active $$; factory_claim_reconcile \"$1\" \"$2\" note"

    assert {output, 1} = shell(command, [c.root, @issue])
    assert output =~ "still present"
    assert File.dir?(Path.join(c.root, @issue))
  end

  test "a killed launcher leaves its claim in place", c do
    command = """
    bash -c 'source "$1"; factory_claim_acquire "$2" "$3" /killed $$; touch "$2/ready"; exec sleep 30' _ "$CLAIM_TEST_SCRIPT" "$1" "$2" &
    child=$!
    while [ ! -f "$1/ready" ]; do sleep 0.02; done
    kill -KILL "$child"
    wait "$child" 2>/dev/null || :
    factory_claim_acquire "$1" "$2" /other 123
    """

    assert {output, 1} = shell(command, [c.root, @issue])
    assert output =~ "already claimed"
  end

  test "a concurrent or interrupted reconciliation cannot move another claim", c do
    assert {_, 0} = shell("factory_claim_acquire \"$1\" \"$2\" /one 99999999", [c.root, @issue])
    File.mkdir!(Path.join(c.root, ".reconcile-#{@issue}"))
    assert {output, 1} = shell("factory_claim_reconcile \"$1\" \"$2\" note", [c.root, @issue])
    assert output =~ "reconciliation"
    assert File.dir?(Path.join(c.root, @issue))
  end

  test "invalid identities cannot select claim paths and partial claims remain reserved", c do
    assert {_, 2} = shell("factory_claim_acquire \"$1\" \"$2\" /one 1", [c.root, "../outside"])
    File.mkdir!(Path.join(c.root, @issue))
    assert {_, 1} = shell("factory_claim_acquire \"$1\" \"$2\" /other 1", [c.root, @issue])

    assert {_, 0} =
             shell("factory_claim_reconcile \"$1\" \"$2\" 'partial claim inspected'", [
               c.root,
               @issue
             ])
  end

  test "launcher releases a successful controller and retains a failed one", c do
    bin = Path.join(c.root, "bin")
    upstream = Path.join(c.root, "upstream")
    scratch = Path.join(c.root, "scratch")
    work = Path.join(c.root, "work")
    codex = Path.join(c.root, "codex")
    for dir <- [bin, Path.join(upstream, "elixir"), scratch, work, codex], do: File.mkdir_p!(dir)

    executable(
      bin,
      "git",
      "if [ \"$3\" = rev-parse ]; then echo be10a1b79df723d6d7612b5651c8522704dafb2e; fi\nexit 0"
    )

    executable(
      bin,
      "node",
      "printf '%s' \"$FACTORY_EVAL_RUN_BINDING\" > \"$HOME/binding\"\nexit 0"
    )

    executable(bin, "mise", "case \"$*\" in *bin/symphony*) exit \"$FAKE_STATUS\";; esac\nexit 0")
    launcher = Path.join(__DIR__, "run-symphony-eval.sh")

    args = [
      launcher,
      upstream,
      scratch,
      work,
      @issue,
      "--i-understand-that-this-will-be-running-without-the-usual-guardrails"
    ]

    env = [
      {"HOME", c.root},
      {"CODEX_HOME", codex},
      {"PATH", bin <> ":/usr/bin:/bin:/usr/sbin:/sbin"}
    ]

    assert {_, 0} =
             System.cmd("bash", args, env: [{"FAKE_STATUS", "0"} | env], stderr_to_stdout: true)

    canonical_root = File.cd!(c.root, fn -> File.cwd!() end)
    binding = :crypto.hash(:sha256, canonical_root) |> Base.encode16(case: :lower)
    assert File.read!(Path.join(c.root, "binding")) == binding

    assert {_, 4} =
             System.cmd("bash", args, env: [{"FAKE_STATUS", "4"} | env], stderr_to_stdout: true)

    {message, status} =
      System.cmd("bash", args, env: [{"FAKE_STATUS", "0"} | env], stderr_to_stdout: true)

    assert status != 0
    assert message =~ "already claimed"
  end

  test "launcher gives local models longer timeouts and refuses hosted credentials", c do
    bin = Path.join(c.root, "bin")
    upstream = Path.join(c.root, "upstream")
    scratch = Path.join(c.root, "scratch")
    work = Path.join(c.root, "work")
    codex = Path.join(c.root, "codex-home")
    for dir <- [bin, Path.join(upstream, "elixir"), scratch, work, codex], do: File.mkdir_p!(dir)

    executable(
      bin,
      "git",
      "if [ \"$3\" = rev-parse ]; then echo be10a1b79df723d6d7612b5651c8522704dafb2e; fi\nexit 0"
    )

    executable(bin, "node", "exit 0")

    executable(
      bin,
      "mise",
      "case \"$*\" in *bin/symphony*) cat \"${@: -1}\" > \"$HOME/used\";; esac\nexit 0"
    )

    args = [
      Path.join(__DIR__, "run-symphony-eval.sh"),
      upstream,
      scratch,
      work,
      @issue,
      "--i-understand-that-this-will-be-running-without-the-usual-guardrails"
    ]

    env = [
      {"HOME", c.root},
      {"CODEX_HOME", codex},
      {"FACTORY_EVAL_LOCAL_MODEL", "qwen:1"},
      {"PATH", bin <> ":/usr/bin:/bin:/usr/sbin:/sbin"}
    ]

    assert {_, 0} = System.cmd("bash", args, env: env, stderr_to_stdout: true)
    used = File.read!(Path.join(c.root, "used"))
    assert used =~ "codex:\n  stall_timeout_ms: 1200000\n"
    assert used =~ "Implement the selected scratch task"
    assert used =~ ~s("tests": "npm run qa passed.")

    File.write!(Path.join(codex, "auth.json"), "{}")
    assert {message, 2} = System.cmd("bash", args, env: env, stderr_to_stdout: true)
    assert message =~ "credential-free"
  end

  test "worker launcher passes only allowlisted variables and disables apps and plugins", c do
    bin = Path.join(c.root, "worker-bin")
    File.mkdir_p!(bin)
    executable(bin, "codex", "/usr/bin/env\nprintf 'ARG %s\\n' \"$@\"")
    workflow = File.read!(Path.join(__DIR__, "../eval/WORKFLOW.md"))
    assert workflow =~ ~s(command: /bin/bash "${FACTORY_EVAL_CODEX_LAUNCHER:?}")

    codex_home = Path.join(c.root, "codex-home")
    workspace = Path.join(c.root, "workspace")
    File.mkdir_p!(codex_home)
    File.mkdir_p!(workspace)

    {output, 0} =
      System.cmd("bash", [Path.join(__DIR__, "codex-worker.sh")],
        cd: workspace,
        env: [
          {"HOME", c.root},
          {"CODEX_HOME", codex_home},
          {"FACTORY_EVAL_CODEX_BIN", Path.join(bin, "codex")},
          {"FACTORY_EVAL_RUN_BINDING", "binding"},
          {"FACTORY_EVAL_CODEX_MODEL", "gpt-6.1-terra"},
          {"LINEAR_API_KEY", "fixture"},
          {"SSH_AUTH_SOCK", "/tmp/fixture"},
          {"UNRELATED_SECRET", "fixture"}
        ],
        stderr_to_stdout: true
      )

    assert output =~ "CODEX_HOME=#{codex_home}"
    assert output =~ ~s(ARG default_permissions="factory")
    assert output =~ "FACTORY_EVAL_RUN_BINDING=binding"
    assert output =~ "FACTORY_EVAL_CODEX_MODEL=gpt-6.1-terra"
    refute output =~ "LINEAR_API_KEY"
    refute output =~ "SSH_AUTH_SOCK"
    refute output =~ "UNRELATED_SECRET"
    assert output =~ "ARG --disable\nARG apps\nARG --disable\nARG plugins"
  end

  defp executable(dir, name, contents) do
    path = Path.join(dir, name)
    File.write!(path, "#!/bin/bash\n" <> contents <> "\n")
    File.chmod!(path, 0o755)
  end

  defp shell(command, args) do
    System.cmd(
      "bash",
      [
        "-c",
        "export CLAIM_TEST_SCRIPT=\"$1\"; source \"$1\"; shift; " <> command,
        "factory-test",
        @script | args
      ],
      stderr_to_stdout: true
    )
  end
end
