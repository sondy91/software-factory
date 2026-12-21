System.put_env("FACTORY_RUN_TEST", "1")
unless Code.ensure_loaded?(FactoryRun), do: Code.require_file("factory_run.exs", __DIR__)
System.put_env("LOCAL_HANDOFF_TEST", "1")
Code.require_file("local_handoff.exs", __DIR__)
ExUnit.start()

defmodule WorkerContinuationTest do
  use ExUnit.Case, async: false
  @issue "11111111-1111-1111-1111-111111111111"

  setup do
    root = Path.join(System.tmp_dir!(), "continuation-#{System.unique_integer([:positive])}")
    work = Path.join(root, "work")
    workspace = Path.join(work, "AS-999")
    File.mkdir_p!(workspace)
    bin = Path.join(root, "bin")
    File.mkdir!(bin)

    File.write!(
      Path.join(bin, "codex"),
      ~S"""
      #!/bin/bash
      [[ -c /dev/stdin ]] || exit 9
      printf '%s\n' "$@" > "$HOME/args"
      [[ "$*" =~ Approved\ result:\ ([0-9a-f]{40}) ]] || exit 2
      result="${BASH_REMATCH[1]}"
      while [[ $# -gt 0 ]]; do
        if [[ "$1" == -C ]]; then workspace="$2"; break; fi
        shift
      done
      printf '%s' "$result" > "$workspace/task-result"
      printf continued > "$HOME/continued"
      """
    )

    File.chmod!(Path.join(bin, "codex"), 0o700)
    env = for key <- ~w(HOME PATH CODEX_HOME), into: %{}, do: {key, System.get_env(key)}
    System.put_env("HOME", root)
    System.put_env("CODEX_HOME", root)
    System.put_env("PATH", bin <> ":" <> env["PATH"])

    on_exit(fn ->
      for {key, value} <- env,
          do: if(value, do: System.put_env(key, value), else: System.delete_env(key))

      File.rm_rf!(root)
    end)

    state = %{
      "issue_id" => @issue,
      "issue_key" => "AS-999",
      "issue_url" => "fixture",
      "repo" => "owner/repo",
      "base" => "main",
      "base_sha" => String.duplicate("a", 40),
      "scratch" => Path.join(root, "scratch"),
      "work" => work,
      "workspace" => workspace
    }

    File.write!(Path.join(root, "run.json"), JSON.encode!(state))

    File.write!(
      Path.join(work, ".factory-outcome.json"),
      JSON.encode!(%{issue_id: @issue, outcome: "blocked", session_id: "native-thread-turn"})
    )

    report = %{
      issue: "AS-999",
      status: "blocked",
      summary: "Need base to finish task",
      tests: "pending",
      improvement: "none"
    }

    File.write!(Path.join(workspace, ".factory-worker-report.json"), JSON.encode!(report))
    run = :crypto.hash(:sha256, root) |> Base.encode16(case: :lower)

    r = %{
      "id" => "base-one",
      "run" => run,
      "operation" => "read",
      "target" => "run.base_sha",
      "reason" => "Compare base",
      "evidence" => "Stopped at base check",
      "expires_at" => System.system_time(:second) + 120
    }

    File.write!(Path.join(workspace, ".factory-worker-access.json"), JSON.encode!(r))
    %{root: root, workspace: workspace, work: work, r: r, bin: bin}
  end

  for mode <- [
        :success,
        :failure,
        :busy,
        :denied,
        :expired,
        :consumed,
        :timeout,
        :hosted_first,
        :local_first
      ] do
    @tag launch: mode
    test "local checkpoint and claimed launch #{mode}", c do
      git = fn args -> {_, 0} = System.cmd("git", args, cd: c.workspace) end
      File.rm!(Path.join(c.workspace, ".factory-worker-access.json"))

      dispatch =
        Path.join([
          c.root,
          "Library/Application Support/SoftwareFactory/queue/dispatches",
          @issue
        ])

      File.mkdir_p!(dispatch)

      File.write!(
        dispatch <> "/intent.json",
        JSON.encode!(%{run: c.root, issue_id: @issue, issue: "AS-999"})
      )

      File.write!(dispatch <> "/outcome.json", JSON.encode!(%{status: "blocked"}))
      git.(["init", "-q", "-b", "factory-eval/" <> @issue])

      git.(
        ~w(-c user.name=fixture -c user.email=test@example.org commit -q --allow-empty -m initial)
      )

      notes = Map.new(~w(task changes tests remaining next), &{&1, "fixture step"})

      assert_raise RuntimeError, ~r/plain summaries/, fn ->
        synthetic =
          Enum.join(["bearer", Integer.to_string(System.unique_integer([:positive]))], " ")

        LocalHandoff.save(c.root, Map.put(notes, "tests", synthetic))
      end

      for option <- ["-u ", "-su", "--user ", "--user=", "--proxy-user "] do
        command = Enum.join(["curl", option <> "a:b", "local"], " ")

        assert_raise RuntimeError, ~r/plain summaries/, fn ->
          LocalHandoff.save(c.root, Map.put(notes, "tests", command))
        end

        refute File.exists?(Path.join(c.root, "local-handoff.json"))
      end

      headers =
        for name <- ["Cookie", "Copied SET-cookie", "request cOoKiE "], do: name <> ": sid=a"

      for sample <-
            headers ++
              [
                JSON.encode!(%{role: "assistant", content: "private"}),
                Enum.join(["xoxb", "fixture"], "-"),
                "Basic" <> " " <> Base.encode64("a:b"),
                "assistant" <> ": private"
              ] do
        assert_raise RuntimeError, ~r/plain summaries/, fn ->
          LocalHandoff.save(c.root, Map.put(notes, "task", sample))
        end
      end

      notes = Map.put(notes, "changes", "git checkout -b feature and run tests -build")
      LocalHandoff.save(c.root, notes)
      path = Path.join(c.root, "local-handoff.json")
      saved = File.read!(path)
      assert Bitwise.band(File.stat!(path).mode, 0o777) == 0o600

      approved = LocalHandoff.approval(c.root, "mtplx/fixture-local")

      for header <- headers do
        File.write!(path, JSON.encode!(Map.put(JSON.decode!(saved), "tests", header)))

        assert_raise RuntimeError, ~r/plain summaries/, fn ->
          LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
        end

        refute File.exists?(c.root <> "/continuation.json")
        refute File.exists?(c.root <> "/args")
      end

      File.write!(path, saved)
      tampered = saved |> JSON.decode!() |> Map.put("head", String.duplicate("b", 40))
      File.write!(path, JSON.encode!(tampered))

      assert_raise RuntimeError, ~r/Checkpoint mismatch/, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
      end

      File.write!(path, saved)

      stub = fn name, cmd ->
        file = Path.join(c.bin, name)
        File.write!(file, "#!/bin/bash\n" <> cmd <> "\n")
        File.chmod!(file, 0o700)
      end

      stub.("curl", ~s(echo '{"data":[{"id":"coding","owned_by":"mtplx"}]}'))

      assert_raise RuntimeError, ~r/load the selected model/, fn ->
        LocalHandoff.preflight!("mtplx/coding")
      end

      assert_raise RuntimeError, ~r/Select one local model/, fn ->
        LocalHandoff.select_model!([])
      end

      stub.("curl", """
      case "$*" in
        *11434/api/ps) echo '{"models":[{"name":"muse-glimmer-1.5:30b-nvfp4-262k"}]}' ;;
        *) echo '{"data":[]}' ;;
      esac
      """)

      assert LocalHandoff.select_model!([]) == "ollama/muse-glimmer-1.5:30b-nvfp4-262k"
      assert :ok = LocalHandoff.preflight!("ollama/muse-glimmer-1.5:30b-nvfp4-262k")

      assert_raise RuntimeError, ~r/load the selected model/, fn ->
        LocalHandoff.preflight!("ollama/not-loaded:30b")
      end

      assert_raise RuntimeError, ~r/Only mtplx\/ and ollama\//, fn ->
        LocalHandoff.preflight!("lmstudio/muse")
      end

      # Single-model servers may omit the loaded field. Test the health fallback
      # separately from the multi-model registry below.
      for {health, accepted} <- [
            {%{ok: true, model: "coding"}, true},
            {%{ok: true, model: "other"}, false},
            {%{ok: false, model: "coding"}, false},
            {%{ok: true, model: "coding", loaded: false}, false}
          ] do
        stub.("curl", """
        case "$*" in
          */health) echo '#{JSON.encode!(health)}' ;;
          *) echo '{"data":[{"id":"coding","owned_by":"mtplx"}]}' ;;
        esac
        """)

        if accepted do
          assert LocalHandoff.select_model!([]) == "mtplx/coding"
          assert :ok = LocalHandoff.preflight!("mtplx/coding")
        else
          assert_raise RuntimeError, ~r/load the selected model/, fn ->
            LocalHandoff.preflight!("mtplx/coding")
          end
        end
      end

      stub.(
        "curl",
        ~s(echo '{"data":[{"id":"Publisher/Inkling","loaded":true,"owned_by":"mtplx"},{"id":"other","loaded":false,"owned_by":"mtplx"}]}')
      )

      assert "mtplx/Publisher/Inkling" = LocalHandoff.select_model!([])
      assert :ok = LocalHandoff.preflight!("mtplx/Publisher/Inkling")
      refute approved == LocalHandoff.approval(c.root, "mtplx/Publisher/Inkling")

      assert_raise RuntimeError, ~r/load the selected model/, fn ->
        LocalHandoff.preflight!("mtplx/other")
      end

      if c.launch == :success do
        model = "mtplx/Publisher/Inkling"
        plan = LocalHandoff.approval(c.root, model)
        # Start from different valid notes. Preflight restores the approved bytes.
        File.write!(
          path,
          JSON.encode!(Map.put(JSON.decode!(saved), "tests", "other valid notes"))
        )

        File.write!(path <> ".saved", saved)

        stub.("curl", ~S"""
        cp "$HOME/local-handoff.json.saved" "$HOME/local-handoff.json"
        echo '{"data":[{"id":"Publisher/Inkling","loaded":true,"owned_by":"mtplx"}]}'
        """)

        assert_raise RuntimeError, ~r/Approval missing or changed/, fn ->
          LocalHandoff.start(c.root, model, plan)
        end

        assert File.read!(path) == saved

        stub.("curl", ~S"""
        echo '{"data":[{"id":"Publisher/Inkling","loaded":false,"owned_by":"mtplx"}]}'
        """)

        assert_raise RuntimeError, ~r/load the selected model/, fn ->
          LocalHandoff.start(c.root, model, plan)
        end

        assert File.read!(path) == saved
        refute File.exists?(c.root <> "/continuation.json")
        refute File.exists?(c.root <> "/args")
      end

      assert_raise RuntimeError, ~r/Check MTPLX/, fn ->
        LocalHandoff.start(c.root, "mtplx/missing", approved)
      end

      assert_raise RuntimeError, ~r/local model ID/, fn ->
        LocalHandoff.start(c.root, "mtplx/../other", approved)
      end

      stub.("curl", "exit 7")

      assert_raise RuntimeError, ~r/Check MTPLX/, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
      end

      stub.(
        "curl",
        ~s(echo '{"data":[{"id":"fixture-local","loaded":true,"owned_by":"mtplx"}]}')
      )

      assert_raise RuntimeError, ~r/Only mtplx\/ and ollama\//, fn ->
        LocalHandoff.start(c.root, "absent:1", approved)
      end

      assert File.read!(path) == saved
      File.mkdir!(Path.join(c.root, "home"))
      File.touch!(Path.join(c.root, "home/config.toml"))

      stub.("codex", ~S"""
      test -d "$HOME/work/.controller-lock" || exit 4
      printf '%s' "$*" > "$HOME/args"
      """)

      File.cd!(c.workspace, fn ->
        assert_raise RuntimeError, ~r/factory run/, fn -> LocalHandoff.save("manual", notes) end
      end)

      File.write!(dispatch <> "/outcome.json", JSON.encode!(%{status: "ready_for_review"}))

      assert_raise RuntimeError, ~r/Reconcile dispatch/, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
      end

      File.write!(dispatch <> "/outcome.json", JSON.encode!(%{status: "blocked"}))
      claim = Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])

      assert_raise RuntimeError, ~r/Approval missing/, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", nil)
      end

      File.touch!(c.root <> "/access-session.jsonl")

      assert_raise RuntimeError, ~r/Reconcile dispatch/, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
      end

      File.rm!(c.root <> "/access-session.jsonl")

      File.write!(c.workspace <> "/.factory-worker-access.json", JSON.encode!(c.r))

      assert_raise RuntimeError, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
      end

      File.rm!(c.workspace <> "/.factory-worker-access.json")
      refute File.exists?(c.root <> "/args")

      assert_raise RuntimeError, ~r/local-decision/, fn ->
        LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
      end

      refute File.exists?(c.root <> "/continuation.json")
      refute File.exists?(c.root <> "/args")

      LocalHandoff.decide(
        c.root,
        "mtplx/fixture-local",
        approved,
        if(c.launch == :denied, do: "deny", else: "approve")
      )

      for extra <- [%{"loaded" => false}, %{"owned_by" => "other"}] do
        metadata =
          Map.merge(%{"id" => "fixture-local", "loaded" => true, "owned_by" => "mtplx"}, extra)

        stub.("curl", "echo '" <> JSON.encode!(%{data: [metadata]}) <> "'")

        assert_raise RuntimeError, ~r/Check MTPLX/, fn ->
          LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
        end

        refute File.exists?(c.root <> "/local-consumed.json")
        refute File.exists?(c.root <> "/spent-" <> approved)
        refute File.exists?(c.root <> "/continuation.json")
        assert File.read!(path) == saved
      end

      stub.(
        "curl",
        ~s(echo '{"data":[{"id":"fixture-local","loaded":true,"owned_by":"mtplx"}]}')
      )

      case c.launch do
        first when first in [:local_first, :hosted_first] ->
          claimed_overlap(c, stub, first, approved)

        :expired ->
          record = c.root <> "/local-decision.json"
          decision = JSON.decode!(File.read!(record))
          File.write!(record, JSON.encode!(%{decision | "expires" => 0}))

          assert_raise RuntimeError, ~r/expired/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          refute File.exists?(c.root <> "/continuation.json")
          refute File.exists?(c.root <> "/args")

        :consumed ->
          File.cp!(c.root <> "/local-decision.json", c.root <> "/local-consumed.json")

          assert_raise File.Error, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          refute File.exists?(c.root <> "/continuation.json")
          refute File.exists?(c.root <> "/args")
          refute File.exists?(claim)

        :denied ->
          assert_raise RuntimeError, ~r/denied/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          refute File.exists?(c.root <> "/args")
          refute File.exists?(claim)
          refute File.exists?(c.work <> "/.controller-lock")
          refute File.exists?(c.root <> "/continuation.json")

        :busy ->
          File.mkdir_p!(claim)

          assert_raise RuntimeError, ~r/issue claim/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          refute File.exists?(c.root <> "/args")
          refute File.exists?(c.workspace <> "/.git/local-writer.lock")

        :timeout ->
          stub.("codex", ~S"""
          (trap "" TERM HUP
           for i in {1..300}; do
             [[ -e "$HOME/release" ]] && break
             sleep 0.05
           done
           touch "$HOME/finished") </dev/null >/dev/null 2>&1 &
          wait
          """)

          assert_raise RuntimeError, ~r/deadline/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved, 700)
          end

          refute File.exists?(c.root <> "/finished")

          assert_raise RuntimeError, ~r/Controller lock/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          File.touch!(c.root <> "/release")

          assert Enum.any?(1..100, fn _ ->
                   Process.sleep(40)
                   File.exists?(c.root <> "/finished")
                 end)

          assert File.dir?(claim)

        :failure ->
          stub.("codex", "exit 7")

          assert_raise RuntimeError, ~r/retained intent/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          assert File.dir?(claim)
          assert File.dir?(c.work <> "/.controller-lock")
          assert File.regular?(c.root <> "/continuation.json")

        :success ->
          LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          args = File.read!(Path.join(c.root, "args"))

          for item <- [
                "fixture-local",
                "workspace-write",
                c.workspace,
                "fixture step",
                ~s(web_search="disabled"),
                "network_access=false"
              ],
              do: assert(args =~ item)

          assert File.dir?(claim)
          assert File.dir?(c.workspace <> "/.git/local-writer.lock")

          assert_raise RuntimeError, ~r/Controller lock/, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end
      end

      if c.launch in [:failure, :consumed, :denied, :timeout] do
        archive = c.root <> "/reconciled"
        File.mkdir!(archive)

        for file <-
              ~w(continuation.json local-decision.json local-consumed.json local-handoff.json) do
          path = Path.join(c.root, file)
          if File.exists?(path), do: File.rename!(path, Path.join(archive, file))
        end

        if c.launch in [:failure, :timeout] do
          File.rename!(claim, archive <> "/claim")
          File.rmdir!(c.work <> "/.controller-lock")
          File.rmdir!(c.workspace <> "/.git/local-writer.lock")
        end

        if c.launch in [:failure, :timeout] do
          for name <- ~w(local-handoff.json local-decision.json),
              do: File.cp!(Path.join(archive, name), Path.join(c.root, name))

          assert_raise File.Error, fn ->
            LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
          end

          refute File.exists?(c.root <> "/continuation.json")

          for name <- ~w(local-handoff.json local-decision.json),
              do: File.rm!(Path.join(c.root, name))
        end

        stub.("codex", ~S(touch "$HOME/restarted"))
        LocalHandoff.save(c.root, notes)
        fresh = LocalHandoff.approval(c.root, "mtplx/fixture-local")
        refute fresh == approved

        assert_raise RuntimeError, fn ->
          LocalHandoff.start(c.root, "mtplx/fixture-local", approved)
        end

        File.cp!(archive <> "/local-decision.json", c.root <> "/local-decision.json")

        assert_raise RuntimeError, ~r/denied/, fn ->
          LocalHandoff.start(c.root, "mtplx/fixture-local", fresh)
        end

        refute File.exists?(c.root <> "/restarted")
        refute File.exists?(c.root <> "/continuation.json")
        File.rm!(c.root <> "/local-decision.json")
        LocalHandoff.decide(c.root, "mtplx/fixture-local", fresh, "approve")
        LocalHandoff.start(c.root, "mtplx/fixture-local", fresh)
        assert File.regular?(c.root <> "/restarted")
        assert File.regular?(archive <> "/local-decision.json")
      end
    end
  end

  defp claimed_overlap(c, stub, first, approved) do
    File.mkdir_p!(c.root <> "/upstream/elixir")
    File.mkdir_p!(c.root <> "/scratch")
    real_git = System.find_executable("git")

    stub.(
      "git",
      ~s(if [[ "$2" == *"/upstream" ]]; then echo be10a1b79df723d6d7612b5651c8522704dafb2e; exit 0; fi\nexec "#{real_git}" "$@")
    )

    stub.("node", "exit 0")

    pause = ~S"""
    echo launched >> "$HOME/started"
    for i in {1..200}; do
      [[ -e "$HOME/release" ]] && exit 0
      sleep 0.05
    done
    exit 1
    """

    stub.("codex", pause)
    stub.("mise", ~S([[ "$*" == *bin/symphony* ]] || exit 0) <> "\n" <> pause)

    hosted = fn ->
      System.cmd(
        "bash",
        [
          Path.join(__DIR__, "run-symphony-eval.sh"),
          c.root <> "/upstream",
          c.root <> "/scratch",
          c.work,
          @issue,
          "--i-understand-that-this-will-be-running-without-the-usual-guardrails"
        ],
        stderr_to_stdout: true
      )
    end

    local = fn -> LocalHandoff.start(c.root, "mtplx/fixture-local", approved) end
    task = Task.async(if(first == :local_first, do: local, else: hosted))

    try do
      assert Enum.any?(1..150, fn _ ->
               Process.sleep(40)
               File.exists?(c.root <> "/started")
             end)

      if first == :local_first do
        assert {msg, 1} = hosted.()
        assert msg =~ "Local writer"
        assert File.regular?(c.root <> "/continuation.json")
      else
        assert_raise RuntimeError, fn -> local.() end
        refute File.exists?(c.root <> "/continuation.json")
        refute File.exists?(c.root <> "/local-consumed.json")
      end

      assert File.read!(c.root <> "/started") == "launched\n"
    after
      File.touch!(c.root <> "/release")
      result = Task.await(task, 10000)
      if first == :hosted_first, do: assert(match?({_, 0}, result))
    end
  end

  for first <- [:local, :hosted] do
    @tag first: first
    test "real launchers allow only #{first} writer when starts overlap", c do
      base = c.root <> "/manual"
      dir = base <> "/work/example"
      File.mkdir_p!(dir)
      File.mkdir_p!(base <> "/upstream/elixir")
      File.mkdir_p!(base <> "/scratch")
      File.mkdir_p!(c.root <> "/home")
      File.touch!(c.root <> "/home/config.toml")
      {_, 0} = System.cmd("git", ~w(init -q -b ordinary), cd: dir)

      {_, 0} =
        System.cmd(
          "git",
          ~w(-c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m base),
          cd: dir
        )

      stub = fn name, body ->
        path = Path.join(c.bin, name)
        File.write!(path, "#!/bin/bash\n" <> body)
        File.chmod!(path, 0o700)
      end

      real_git = System.find_executable("git")

      stub.(
        "git",
        ~s(if [[ "$2" == *"/upstream" ]]; then echo be10a1b79df723d6d7612b5651c8522704dafb2e; exit 0; fi\nexec "#{real_git}" "$@")
      )

      stub.("node", "exit 0")

      stub.(
        "curl",
        ~s(echo '{"data":[{"id":"fixture-local","loaded":true,"owned_by":"mtplx"}]}')
      )

      pause = ~S"""
      echo launched >> "$HOME/started"
      for i in {1..200}; do
        [[ -e "$HOME/release" ]] && exit 0
        sleep 0.05
      done
      exit 1
      """

      stub.(
        "codex",
        pause
        |> String.replace("&& exit 0", "&& break")
        |> Kernel.<>("\n")
        |> String.replace("exit 1", ~S"""
        (sleep 1; touch "$HOME/descendant-finished") </dev/null >/dev/null 2>&1 &
        exit 0
        """)
      )

      stub.("mise", ~S([[ "$*" == *bin/symphony* ]] || exit 0) <> "\n" <> pause)
      script = Path.join(__DIR__, "run-symphony-eval.sh")

      hosted = fn ->
        System.cmd(
          "bash",
          [
            script,
            base <> "/upstream",
            base <> "/scratch",
            base <> "/work",
            @issue,
            "--i-understand-that-this-will-be-running-without-the-usual-guardrails"
          ],
          stderr_to_stdout: true
        )
      end

      File.cd!(dir, fn ->
        notes = Map.new(~w(task changes tests remaining next), &{&1, "manual test"})
        LocalHandoff.save("manual", notes)
        digest = LocalHandoff.approval("manual", "mtplx/fixture-local")
        local = fn -> LocalHandoff.start("manual", "mtplx/fixture-local", digest) end
        first = c.first
        task = Task.async(if(first == :local, do: local, else: hosted))

        assert Enum.any?(1..100, fn _ ->
                 Process.sleep(40)
                 File.exists?(c.root <> "/started")
               end)

        if first == :local do
          assert {msg, 1} = hosted.()
          assert msg =~ "Local writer"
        else
          assert_raise RuntimeError, ~r/Hosted controller|Claimed workspace/, local
        end

        assert File.read!(c.root <> "/started") == "launched\n"
        File.touch!(c.root <> "/release")
        result = Task.await(task)
        if first == :hosted, do: assert(match?({_, 0}, result))
        refute File.exists?(base <> "/work/.controller-lock")

        if first == :local do
          assert File.dir?(dir <> "/.git/local-writer.lock")
          assert {msg, 1} = hosted.()
          assert msg =~ "Local writer"

          assert Enum.any?(1..100, fn _ ->
                   Process.sleep(30)
                   File.exists?(c.root <> "/descendant-finished")
                 end)

          File.rmdir!(dir <> "/.git/local-writer.lock")
          assert {_, 0} = hosted.()
        else
          local.()
        end

        assert Enum.any?(1..100, fn _ ->
                 Process.sleep(30)
                 File.exists?(c.root <> "/descendant-finished")
               end)

        assert File.read!(c.root <> "/started") == "launched\nlaunched\n"
      end)
    end
  end

  test "hosted launcher backs off an occupied local workspace and unwinds ownership", c do
    {_, 0} = System.cmd("git", ["init", "-q"], cd: c.workspace)
    File.mkdir!(c.workspace <> "/.git/local-writer.lock")

    {message, 1} =
      System.cmd(
        "bash",
        [Path.join(__DIR__, "continue-worker.sh"), c.workspace, c.work, @issue, "test"],
        stderr_to_stdout: true
      )

    assert message =~ "Local writer"
    refute File.exists?(c.work <> "/.controller-lock")

    refute File.exists?(
             c.root <> "/Library/Application Support/SoftwareFactory/claims/" <> @issue
           )
  end

  test "manual checkout with registry alias is rejected", c do
    File.rm!(c.root <> "/run.json")
    File.rm!(c.workspace <> "/.factory-worker-report.json")
    {_, 0} = System.cmd("git", ["init", "-q", "-b", "main"], cd: c.workspace)
    File.ln_s!(c.workspace, c.root <> "/alias")
    folder = Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])
    File.mkdir_p!(folder)
    File.write!(folder <> "/work-root", c.root <> "/alias")

    File.cd!(c.workspace, fn ->
      assert_raise RuntimeError, ~r/Claimed workspace/, fn -> LocalHandoff.save("manual", %{}) end
    end)
  end

  test "review, explicit approval, fixed result and one bounded continuation", c do
    review = FactoryRun.review!(c.root)
    assert review["access_request"] == c.r
    refute File.exists?(Path.join(c.root, "continued"))
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    assert b["session"] == "native-thread-turn"
    assert b["issue_id"] == @issue
    assert b["request"] == c.r
    assert {:error, :not_approved} = WorkerAccess.continue(pid, c.r, b)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    assert :ok = WorkerAccess.continue(pid, c.r, b)
    assert File.read!(Path.join(c.root, "continued")) == "continued"
    assert File.read!(Path.join(c.workspace, "task-result")) == String.duplicate("a", 40)
    args = File.read!(Path.join(c.root, "args"))
    assert args =~ String.duplicate("a", 40)
    assert args =~ "--sandbox\nworkspace-write"
    refute args =~ "--ignore-rules"
    refute args =~ "--ignore-user-config"
    assert args =~ "native-thread-turn"
    refute args =~ c.r["id"]
    assert {:error, :not_approved} = WorkerAccess.continue(pid, c.r, b)
    GenServer.stop(pid)
    assert {:stop, :reconcile} = WorkerAccess.init({c.root, c.r, self(), b})
    assert_raise RuntimeError, ~r/reconciliation/, fn -> FactoryRun.validate_run!(c.root) end
  end

  test "denial and foreign caller cannot deliver", c do
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)

    assert {:error, :not_operator} =
             Task.async(fn -> WorkerAccess.continue(pid, c.r, b) end) |> Task.await()

    :ok = WorkerAccess.decide(pid, c.r, :deny)
    assert {:error, :not_approved} = WorkerAccess.continue(pid, c.r, b)
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "stale lineage invalidates approval", c do
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, c.r, :approve)

    assert {:error, :stale_or_changed} =
             WorkerAccess.continue(pid, c.r, %{b | "session" => "other"})

    assert {:error, :not_approved} = WorkerAccess.continue(pid, c.r, b)
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "changed request, outcome or active controller prevents launch", c do
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    File.mkdir!(Path.join(c.work, ".controller-lock"))
    assert {:error, :stale_or_changed} = WorkerAccess.continue(pid, c.r, b)
    File.rmdir!(Path.join(c.work, ".controller-lock"))

    File.write!(
      Path.join(c.workspace, ".factory-worker-access.json"),
      JSON.encode!(%{c.r | "reason" => "changed"})
    )

    assert {:error, :stale_or_changed} = WorkerAccess.continue(pid, c.r, b)
    File.write!(Path.join(c.work, ".factory-outcome.json"), "{}")
    assert {:error, :stale_or_changed} = WorkerAccess.continue(pid, c.r, b)
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "expired approval cannot deliver", c do
    r = %{c.r | "expires_at" => System.system_time(:second) + 1}
    File.write!(Path.join(c.workspace, ".factory-worker-access.json"), JSON.encode!(r))
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, r, :approve)
    Process.sleep(1100)
    assert {:error, :stale_or_changed} = WorkerAccess.continue(pid, r, b)
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "failure retains locks and prevents retry or restart", c do
    File.write!(Path.join(c.bin, "codex"), "#!/bin/bash\nexit 3\n")
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    assert {:error, :reconcile} = WorkerAccess.continue(pid, c.r, b)
    assert File.dir?(Path.join(c.work, ".controller-lock"))
    assert File.read!(Path.join(c.root, "access-session.jsonl")) =~ "uncertain"
    GenServer.stop(pid)
    assert {:stop, :reconcile} = WorkerAccess.init({c.root, c.r, self(), b})
  end

  test "existing issue claim prevents simultaneous worker", c do
    claim = Path.join([c.root, "Library/Application Support/SoftwareFactory/claims", @issue])
    File.mkdir_p!(claim)
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    assert {:error, :reconcile} = WorkerAccess.continue(pid, c.r, b)
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "restart before delivery is fenced", c do
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    GenServer.stop(pid)
    assert {:stop, :reconcile} = WorkerAccess.init({c.root, c.r, self(), b})
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "changed source record blocks delivery before launching", c do
    {:ok, pid, b} = FactoryRun.continuation_session!(c.root)
    :ok = WorkerAccess.decide(pid, c.r, :approve)
    File.write!(Path.join(c.root, "run.json"), "{}")
    assert {:error, :stale_or_changed} = WorkerAccess.continue(pid, c.r, b)
    refute File.exists?(Path.join(c.root, "continued"))
  end

  test "missing native session is reviewable but cannot continue", c do
    path = Path.join(c.work, ".factory-outcome.json")

    File.write!(
      path,
      JSON.encode!(%{issue_id: @issue, outcome: "blocked", session_id: "unavailable"})
    )

    assert FactoryRun.review!(c.root)["worker_outcome"]["session_id"] == "unavailable"

    assert_raise RuntimeError, ~r/stopped selected worker session/, fn ->
      FactoryRun.continuation_session!(c.root)
    end

    refute File.exists?(Path.join(c.root, "access-session.jsonl"))
  end
end
