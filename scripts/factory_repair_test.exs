System.put_env("FACTORY_DELIVER_TEST", "1")
unless Code.ensure_loaded?(FactoryDeliver), do: Code.require_file("factory_deliver.exs", __DIR__)
ExUnit.start()

defmodule FactoryRepairTest do
  use ExUnit.Case, async: true

  @id "44444444-4444-4444-4444-444444444444"
  @pr "https://github.com/sondy91/software-factory/pull/7"
  @cloud {:cloud, %{"harness" => "codex", "label" => "hosted", "model" => "gpt-6.1-terra"}}

  setup do
    base = Path.join(System.tmp_dir!(), "factory-repair-#{System.unique_integer([:positive])}")
    queue = Path.join(base, "queue")
    run = Path.join([queue, "runs", "AS-990-0000000000000000"])
    workspace = Path.join([run, "work", "AS-990"])
    File.mkdir_p!(workspace)
    on_exit(fn -> File.rm_rf!(base) end)
    git(workspace, ["init", "-q", "-b", "main"])
    git(workspace, ["config", "user.name", "Test"])
    git(workspace, ["config", "user.email", "test@example.com"])
    File.write!(Path.join(workspace, "a.md"), "before\n")
    git(workspace, ["add", "."])
    git(workspace, ["commit", "-qm", "chore: baseline"])
    sha = git(workspace, ["rev-parse", "HEAD"])
    git(workspace, ["switch", "-qc", "factory-eval/#{@id}"])
    File.write!(Path.join(workspace, "a.md"), "after\n")
    File.write!(Path.join(workspace, ".git/info/exclude"), "/.factory-worker-report.json\n")

    state = %{
      "issue_id" => @id,
      "issue_key" => "AS-990",
      "issue_url" => "https://linear.app/austins-personal-workspace/issue/AS-990",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => sha,
      "scratch" => Path.join(run, "scratch"),
      "work" => Path.join(run, "work"),
      "workspace" => workspace,
      "harness" => "codex",
      "model" => "gpt-6.1-terra"
    }

    FactoryOps.write!(Path.join(run, "run.json"), state)

    FactoryOps.write!(Path.join([run, "work", ".factory-outcome.json"]), %{
      issue_id: @id,
      outcome: "finished"
    })

    FactoryOps.write!(Path.join(workspace, ".factory-worker-report.json"), report("Original."))
    {_, digest} = FactoryRun.snapshot!(run)
    commit = FactoryRun.commit_unattended!(run, digest, "docs: change")

    path = Path.join(base, "models.json")

    FactoryOps.write!(path, %{
      models: %{"model-muse" => "muse:30b"},
      fallback: "model-muse",
      grok: %{}
    })

    %{
      base: base,
      queue: queue,
      run: run,
      workspace: workspace,
      state: state,
      commit: commit,
      path: path,
      claim: Path.join([base, "claims", @id]),
      opts: [path: path, get: &ollama/2, state: base, simulate: nil]
    }
  end

  defp git(dir, args) do
    {out, 0} = System.cmd("git", ["-C", dir | args], stderr_to_stdout: true)
    String.trim(out)
  end

  defp ollama("/api/tags", _), do: %{"models" => [%{"name" => "muse:30b", "digest" => "d1"}]}
  defp ollama(_, _), do: %{}

  defp usage(c, used) do
    reading = %{"windows" => [%{"used" => used, "resets_at" => System.os_time(:second) + 900}]}
    [read: fn _ -> reading end] ++ c.opts
  end

  defp report(summary, status \\ "ready"),
    do: %{
      "issue" => "AS-990",
      "status" => status,
      "summary" => summary,
      "tests" => "QA passed",
      "improvement" => "none"
    }

  defp brief(c),
    do: %{
      "title" => "Change a",
      "criteria" => "## Acceptance criteria\n\n* a.md says fixed.",
      "head" => FactoryRun.tip!(c.run),
      "blocking" => [
        %{
          "id" => "F1",
          "severity" => "high",
          "location" => "a.md:L1",
          "problem" => "Wrong word.",
          "fix" => "Say fixed.",
          "verify" => "Read it."
        }
      ],
      "optional" => []
    }

  defp worker(edit, outcome \\ %{}) do
    fn _harness, root, _work, workspace, _timeout, _env ->
      edit.(workspace)

      FactoryOps.write!(
        Path.join(root, "outcome.json"),
        Map.merge(
          %{"ok" => true, "ended" => true, "session" => "s1", "session_id" => "s1-t1"},
          outcome
        )
      )
    end
  end

  defp edit(text, status \\ "ready") do
    fn workspace ->
      if text, do: File.write!(Path.join(workspace, "a.md"), text)

      FactoryOps.write!(
        Path.join(workspace, ".factory-worker-report.json"),
        report("Fixed.", status)
      )
    end
  end

  defp attempt(c, launch, n \\ 1, screen \\ fn _ -> nil end, extra \\ []) do
    opts = Keyword.merge([launch: launch, deps: nil, inspect: fn _ -> [] end], extra)
    FactoryRepair.run!(c.queue, c.run, n, @cloud, brief(c), screen, opts)
  end

  defp untouched?(c),
    do:
      git(c.workspace, ["rev-parse", "HEAD"]) == c.commit and
        git(c.workspace, ["status", "--porcelain"]) == ""

  test "a repair is made in a clone, then committed on top of the reviewed commit", c do
    launch =
      worker(fn workspace ->
        assert File.dir?(c.claim)
        assert workspace != c.workspace
        assert git(workspace, ["remote"]) == ""
        edit("fixed\n").(workspace)
      end)

    assert {:fixed, digest, "docs: address review findings for as-990" = message} =
             attempt(c, launch)

    refute File.exists?(c.claim)
    prompt = File.read!(Path.join(FactoryRepair.folder(c.run, 1), "prompt.md"))
    assert prompt =~ "F1 (high) at a.md:L1: Wrong word." and prompt =~ "a.md says fixed."

    tip = FactoryRepair.commit!(c.run, 1, digest, message)
    assert FactoryOps.read(Path.join(c.run, "commit.json"))["commit"] == c.commit
    assert {_, %{"summary" => "Original."}} = FactoryRun.validate_run!(c.run)

    assert %{
             "builder" => "s1",
             "repair" => %{"commit" => ^tip, "report" => %{"summary" => "Fixed."}}
           } =
             FactoryRepair.facts!(c.run, 1)

    {plan, _} = FactoryRun.publication!(c.run, "Evidence")
    assert plan.commit == tip and plan.previous == c.commit
    assert plan.body =~ "Operator-created commit: `#{tip}`"

    assert {:fixed, digest, message} = attempt(c, worker(edit("fixed again\n")), 2)
    last = FactoryRepair.commit!(c.run, 2, digest, message)
    assert {%{commit: ^last, previous: ^tip}, _} = FactoryRun.publication!(c.run, "Evidence")

    assert {:fixed, digest, message} = attempt(c, worker(edit("once more\n")), 3)

    assert_raise RuntimeError, ~r/no repair rounds/, fn ->
      FactoryRepair.commit!(c.run, 3, digest, message)
    end
  end

  test "new, deleted and renamed files survive the trip from the clone", c do
    launch =
      worker(fn ws ->
        File.mkdir_p!(Path.join(ws, "docs"))
        File.rename!(Path.join(ws, "a.md"), Path.join(ws, "docs/b.md"))
        File.write!(Path.join(ws, "empty.md"), "")
        File.write!(Path.join(ws, "c.md"), "caf\u00e9\n")
        edit(nil).(ws)
      end)

    assert {:fixed, digest, message} = attempt(c, launch)
    FactoryRepair.commit!(c.run, 1, digest, message)
    assert git(c.workspace, ["ls-files"]) == "c.md\ndocs/b.md\nempty.md"
  end

  test "repairs without a usable fix leave the workspace alone", c do
    cases = [
      {worker(edit(nil)), "no changes"},
      {worker(edit("before\n")), "undid the whole change"},
      {worker(edit("x\n", "blocked")), "reported a blocker: Fixed."},
      {worker(fn _ -> :ok end), "no usable report"},
      {worker(edit("x\n"), %{"ok" => false, "message" => "ran out of time"}), "ran out of time"}
    ]

    for {{launch, why}, n} <- Enum.with_index(cases, 1) do
      assert {:gave_up, reason} = attempt(c, launch, n)
      assert reason =~ why
      assert untouched?(c)
      refute File.exists?(c.claim)
    end
  end

  test "flagged, unsafe or unconfirmed repairs stop for the operator", c do
    assert_raise RuntimeError, ~r/Needs manual review: flagged/, fn ->
      attempt(c, worker(edit("x\n")), 1, fn _ -> "flagged" end)
    end

    # A round is attempted once.
    assert_raise File.Error, fn -> attempt(c, worker(edit("x\n")), 1) end

    assert_raise RuntimeError, ~r/unexpected Git configuration/, fn ->
      attempt(
        c,
        worker(fn ws ->
          edit("x\n").(ws)
          git(ws, ["config", "core.fsmonitor", "true"])
        end),
        2
      )
    end

    assert untouched?(c)

    assert_raise RuntimeError, ~r/still active/, fn ->
      attempt(c, worker(edit("x\n")), 3, fn _ -> nil end, inspect: fn _ -> ["PID 1"] end)
    end

    assert File.dir?(c.claim)
    assert File.dir?(Path.join([FactoryRepair.folder(c.run, 3), "work", ".controller-lock"]))
    assert untouched?(c)
  end

  test "a Grok repair needs the adapter's confirmation", c do
    choice = {:cloud, %{"harness" => "grok", "label" => "hosted", "model" => "grok-4.7"}}

    launch = fn "grok", root, _, workspace, _, _ ->
      assert FactoryOps.read(Path.join(root, "grok-settings.json"))["model"] == "grok-4.7"
      worker(edit("x\n")).("grok", root, nil, workspace, nil, nil)
    end

    assert_raise RuntimeError, ~r/did not confirm/, fn ->
      FactoryRepair.run!(c.queue, c.run, 1, choice, brief(c), fn _ -> nil end,
        launch: launch,
        deps: nil,
        inspect: fn _ -> [] end
      )
    end
  end

  test "the repair worker follows the run's model and the usage rules", c do
    choose = &FactoryRepair.choose(c.queue, &1, usage(c, &2))
    assert choose.(c.state, 10) == @cloud
    assert {:local, %{"model" => "muse:30b"}, %{"from" => "codex"}} = choose.(c.state, 95)

    grok = Map.merge(c.state, %{"harness" => "grok", "model" => "grok-4.7"})
    assert {:cloud, %{"harness" => "grok", "cutoff" => 80}} = choose.(grok, 10)

    local =
      Map.merge(c.state, %{
        "provider" => "ollama",
        "model" => "muse:30b",
        "model_label" => "model-muse"
      })

    assert {:local, %{"model" => "muse:30b"}} = choose.(local, 100)
    assert {:wait, _} = choose.(%{local | "model" => "other"}, 10)

    FactoryOps.write!(c.path, %{grok: %{}})
    assert {:wait, why} = choose.(c.state, 10)
    assert why =~ "deferred"
    assert {:wait, _} = choose.(grok, 95)
  end

  test "later reviews keep the recorded reviewer", c do
    ledger = Path.join(c.run, "independent-review.json")
    FactoryOps.write!(ledger, %{rounds: [%{}], reviewer: "gpt-6.2-sol", harness: "codex"})
    choose = &FactoryDeliver.choose(c.queue, c.run, usage(c, &1))
    assert %{reviewer: {:codex, "gpt-6.2-sol"}, spare: nil, move: nil} = choose.(10)
    assert %{reviewer: {:wait, _}} = choose.(95)
    FactoryModels.trial!([run: fn _, _ -> %{"passed" => true} end] ++ c.opts)
    assert %{reviewer: {:local, "muse:30b"}, move: %{"from" => "codex"}} = choose.(95)

    FactoryOps.write!(ledger, %{rounds: [%{}], reviewer: "muse:30b", harness: "ollama"})
    File.rm!(Path.join(c.queue, "deferral.json"))
    assert %{reviewer: {:local, "muse:30b"}, move: nil} = choose.(0)
  end

  # --- Delivery steps ---

  defp ops(verdicts, overrides \\ %{}) do
    owner = self()
    {:ok, left} = Agent.start_link(fn -> verdicts end)

    Map.merge(
      %{
        ci: fn _ -> :passed end,
        review_wait: fn -> false end,
        review: fn _ ->
          {decision, next} = Agent.get_and_update(left, fn [v | rest] -> {v, rest} end)
          %{"decision" => decision, "approval" => "ok", "next" => next}
        end,
        post: fn run, "ok" -> FactoryDeliver.read(run)["decision"] end,
        repair_wait: fn _ -> false end,
        repair: fn _, n, _ ->
          send(owner, {:repair, n})
          {:fixed, "digest", "fix: x"}
        end,
        fix: fn _, n, "digest", "fix: x" -> "sha#{n}" end,
        push: fn _ -> @pr end,
        followup: fn _, @pr, why ->
          send(owner, {:followup, why})
          %{"issue" => "AS-991", "url" => "https://linear.app/x/issue/AS-991"}
        end,
        promote: fn _ ->
          send(owner, :promote)
          :synced
        end,
        notify: fn title, body -> send(owner, {:note, title, body}) end
      },
      overrides
    )
  end

  defp deliver(c, ops) do
    FactoryOps.write!(Path.join(c.run, "delivery.json"), %{
      "issue" => "AS-990",
      "step" => "ci",
      "pr" => @pr,
      "since" => System.os_time(:second)
    })

    Enum.reduce(1..30, nil, fn _, _ ->
      d = FactoryDeliver.read(c.run)
      if FactoryDeliver.active?(d), do: FactoryDeliver.advance(c.run, d, ops), else: d
    end)
  end

  test "delivery repairs, reviews again and files what is left", c do
    d = deliver(c, ops([{"repair", "repair"}, {"pass", "followup"}]))
    assert %{"step" => "done", "repairs" => 1, "commit" => "sha1", "followup" => "AS-991"} = d
    assert_received {:repair, 1}
    assert_received {:followup, nil}
    assert_received :promote
    assert_received {:note, "AS-990 is ready for review", body}
    assert body =~ "AS-991"
  end

  test "blockers left at the end keep the PR a draft", c do
    again = {"repair", "repair"}
    d = deliver(c, ops([again, again, {"repair", "followup"}]))
    assert %{"step" => "parked", "repairs" => 2, "followup" => "AS-991", "reason" => reason} = d
    assert reason == "Independent review decided: repair. Follow-up: AS-991"
    assert_received {:repair, 2}

    # The delivery record enforces the same cap as the ledger.
    assert %{"step" => "parked", "repairs" => 2} = deliver(c, ops([again, again, again]))
    refute_received {:repair, 3}

    d = deliver(c, ops([again], %{repair: fn _, _, _ -> {:gave_up, "No changes."} end}))
    assert d["reason"] =~ "No changes. Follow-up: AS-991"
    assert_received {:followup, "No changes."}

    assert %{"step" => "parked", "parked_at" => "post"} = deliver(c, ops([{"hold", "stop"}]))
    refute_received :promote
  end

  test "a repair waits for a worker, and uncertain writes park", c do
    again = [{"repair", "repair"}]
    waiting = ops(again, %{repair_wait: fn _ -> true end})
    d = deliver(c, waiting)
    assert %{"step" => "repair"} = d
    refute d["inflight"]
    refute_received {:repair, _}

    assert %{"step" => "followup", "why" => why} =
             FactoryDeliver.advance(c.run, %{d | "since" => 0}, waiting)

    assert why =~ "within a day"

    for {step, override} <- [
          {"repair", %{repair: fn _, _, _ -> raise "unconfirmed" end}},
          {"push", %{push: fn _ -> raise "gh failed" end}},
          {"followup",
           %{repair: fn _, _, _ -> {:gave_up, "x"} end, followup: fn _, _, _ -> raise "down" end}}
        ] do
      assert %{"step" => "parked", "parked_at" => ^step} = deliver(c, ops(again, override))
    end

    stuck = %{"issue" => "AS-990", "step" => "followup", "inflight" => "followup"}
    assert %{"reason" => reason} = FactoryDeliver.advance(c.run, stuck, ops([]))
    assert reason =~ "interrupted"
  end

  test "notifications name the issue", c do
    dispatch = Path.join([c.queue, "dispatches", @id])
    File.mkdir_p!(dispatch)

    FactoryOps.write!(Path.join(dispatch, "intent.json"), %{
      issue_id: @id,
      issue: "AS-990",
      run: c.run,
      title: "Change a"
    })

    notify = FactoryDeliver.notifier(c.queue, fn _, body -> body end)
    assert notify.("AS-990 is parked", "CI failed") == "Change a. CI failed"
    assert notify.("AS-1 is parked", "CI failed") == "CI failed"
  end
end
