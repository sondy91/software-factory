unless Code.ensure_loaded?(FactoryQueue) do
  System.put_env("FACTORY_QUEUE_TEST", "1")
  Code.require_file("factory_queue.exs", __DIR__)
end

unless Code.ensure_loaded?(FactoryRepair), do: Code.require_file("factory_repair.exs", __DIR__)

defmodule FactoryDeliver do
  @moduledoc """
  Opt-in unattended delivery (ADR 0007) with bounded repair (ADR 0010). Each
  tick advances every enrolled run by one step. Progress lives in
  delivery.json; outcome.json is never touched.
  """

  @steps ~w(screen commit publish ci review post repair fix push followup promote)
  @writes ~w(commit publish review post repair fix push followup promote)
  @slow ~w(review repair)
  # Three review rounds leave room for two repairs.
  @repairs 2
  @repair_wait 86_400
  @loop {"FACTORY_REVIEW_LOOP", "1"}
  @ci_limit 3600
  @ci_errors 5
  @evidence "Published by the factory controller under the standing authorization in ADR 0007. " <>
              "The controller screened this diff and ran no candidate code on the host. " <>
              "GitHub CI and an independent review must pass before this PR is marked ready."

  def read(run), do: FactoryOps.read(Path.join(run, "delivery.json"))
  def active?(%{"step" => step}), do: step in @steps
  def active?(_), do: false

  def all(queue) do
    for %{"run" => run, "status" => "ready_for_review"} <- FactoryQueue.dispatches(queue),
        not File.exists?(Path.join(run, "cleanup.done")),
        %{} = delivery <- [read(run)],
        do: {run, delivery}
  end

  # Hand a manually published draft to the controller for CI, review and promotion.
  def adopt!(run, issue, url) do
    if File.exists?(Path.join(run, "independent-review.json")),
      do: raise("This run already had an independent review.")

    save!(run, %{
      "issue" => issue,
      "step" => "ci",
      "pr" => url,
      "adopted" => true,
      "since" => now()
    })
  end

  def tick(queue), do: tick(queue, live_ops(queue))

  def tick(queue, ops) do
    lock = Path.join(queue, "delivery.lock")

    if acquire(lock) do
      try do
        {results, _} =
          queue
          |> all()
          |> Enum.reverse()
          |> Enum.filter(fn {_, d} -> active?(d) end)
          |> Enum.map_reduce(false, fn {run, d}, reviewed ->
            # One review or repair per tick keeps the tick bounded.
            if d["step"] in @slow and reviewed,
              do: {{run, d}, reviewed},
              else: {{run, advance(run, d, ops)}, reviewed or d["step"] in @slow}
          end)

        results
      after
        File.rm(lock)
      end
    else
      []
    end
  end

  defp acquire(lock) do
    case File.open(lock, [:write, :exclusive]) do
      {:ok, file} ->
        IO.write(file, System.pid())
        File.close(file)
        true

      {:error, :eexist} ->
        pid = lock |> File.read() |> elem(1) |> to_string() |> String.trim()

        alive? =
          Regex.match?(~r/\A[0-9]+\z/, pid) and
            match?({_, 0}, System.cmd("kill", ["-0", pid], stderr_to_stdout: true))

        # An interrupted step is parked on the next advance, so a dead lock is safe to clear.
        if alive? or pid == "" do
          false
        else
          File.rm(lock)
          acquire(lock)
        end

      _ ->
        false
    end
  end

  def advance(run, %{"inflight" => step} = d, ops) when is_binary(step),
    do: park(run, d, "The #{step} step was interrupted. Check its result by hand.", ops)

  def advance(run, %{"step" => step} = d, ops) do
    d =
      if step in @writes and not hold?(step, run, d, ops),
        do: save!(run, Map.put(d, "inflight", step)),
        else: d

    try do
      case step(step, run, d, ops) do
        {:next, next, changes} ->
          d
          |> Map.drop(~w(inflight errors))
          |> Map.merge(changes)
          |> Map.merge(%{"step" => next, "since" => now()})
          |> then(&save!(run, &1))
          |> tap(fn saved ->
            if next == "done" do
              left =
                if saved["followup"], do: " Remaining findings: #{saved["followup"]}", else: ""

              ops.notify.("#{saved["issue"]} is ready for review", "#{saved["pr"]}#{left}")
            end
          end)

        {:wait, changes} ->
          save!(run, Map.merge(d, changes))

        {:park, reason} ->
          park(run, d, reason, ops)

        {:park, reason, changes} ->
          park(run, Map.merge(d, changes), reason, ops)
      end
    rescue
      error -> park(run, d, "#{step} failed: #{Exception.message(error)}", ops)
    end
  end

  defp hold?("review", run, _d, ops), do: waiting?(ops.review_wait, run)

  defp hold?("repair", run, d, ops),
    do: not expired?(d) and waiting?(ops.repair_wait, run)

  defp hold?(_step, _run, _d, _ops), do: false

  defp expired?(d), do: now() - (d["since"] || 0) > @repair_wait

  defp waiting?(wait, run) when is_function(wait, 1), do: wait.(run)
  defp waiting?(wait, _run), do: wait.()

  defp step("screen", run, _d, ops) do
    {digest, message} = ops.screen.(run)
    {:next, "commit", %{"digest" => digest, "message" => message}}
  end

  defp step("commit", run, d, ops),
    do: {:next, "publish", %{"commit" => ops.commit.(run, d["digest"], d["message"])}}

  defp step("publish", run, _d, ops), do: {:next, "ci", %{"pr" => ops.publish.(run, @evidence)}}

  defp step("ci", run, d, ops) do
    status =
      try do
        ops.ci.(run)
      rescue
        error ->
          message = Exception.message(error)
          errors = (d["errors"] || 0) + 1

          # Only transport failures are retried. A moved base or head parks at once.
          if message =~ ~r/\A(git|gh) failed/ and errors < @ci_errors,
            do: {:error, errors},
            else: reraise(error, __STACKTRACE__)
      end

    cond do
      status == :passed -> {:next, "review", %{}}
      status == :failed -> {:park, "CI failed"}
      now() - (d["since"] || 0) > @ci_limit -> {:park, "CI did not finish within an hour"}
      match?({:error, _}, status) -> {:wait, %{"errors" => elem(status, 1)}}
      true -> {:wait, %{"errors" => 0}}
    end
  end

  defp step("review", run, d, ops) do
    if d["inflight"] do
      case ops.review.(run) do
        # The ledger moved to the local reviewer. Review again on the next tick.
        %{"decision" => "handoff", "reviewer" => reviewer} when not is_map_key(d, "handoff") ->
          {:next, "review", %{"handoff" => reviewer}}

        %{"decision" => decision, "approval" => approval} = result ->
          {:next, "post",
           %{"decision" => decision, "review_approval" => approval, "next" => result["next"]}}
      end
    else
      {:wait, %{}}
    end
  end

  defp step("post", run, d, ops) do
    decision = ops.post.(run, d["review_approval"])
    same? = decision == d["decision"]

    cond do
      same? and d["next"] == "followup" ->
        {:next, "followup", %{}}

      same? and decision == "pass" ->
        {:next, "promote", %{}}

      same? and decision == "repair" and d["next"] == "repair" ->
        if (d["repairs"] || 0) < @repairs,
          do: {:next, "repair", %{}},
          else: {:next, "followup", %{"why" => "No repair rounds are left."}}

      true ->
        {:park, "Independent review decided: #{decision}"}
    end
  end

  defp step("repair", _run, d, _ops) when not is_map_key(d, "inflight"), do: {:wait, %{}}

  defp step("repair", run, d, ops) do
    n = (d["repairs"] || 0) + 1

    result =
      if expired?(d),
        do: {:gave_up, "No worker was available for a repair within a day."},
        else: ops.repair.(run, n, d["adopted"] == true)

    case result do
      {:fixed, digest, message} ->
        {:next, "fix", %{"repairs" => n, "digest" => digest, "message" => message}}

      {:gave_up, why} ->
        {:next, "followup", %{"why" => FactoryOps.clean(why, 400)}}
    end
  end

  defp step("fix", run, d, ops),
    do: {:next, "push", %{"commit" => ops.fix.(run, d["repairs"], d["digest"], d["message"])}}

  defp step("push", run, d, ops) do
    if ops.push.(run) == d["pr"],
      do: {:next, "ci", %{}},
      else: {:park, "The repair reached a different PR"}
  end

  defp step("followup", run, d, ops) do
    %{"issue" => issue, "url" => url} = ops.followup.(run, d["pr"], d["why"])
    made = %{"followup" => issue, "followup_url" => url}

    if d["decision"] == "pass" do
      {:next, "promote", made}
    else
      reason =
        Enum.join(
          Enum.reject(
            ["Independent review decided: #{d["decision"]}.", d["why"], "Follow-up: #{issue}"],
            &is_nil/1
          ),
          " "
        )

      {:park, reason, made}
    end
  end

  defp step("promote", run, _d, ops) do
    case ops.ci.(run) do
      :passed ->
        :synced = ops.promote.(run)
        {:next, "done", %{}}

      other ->
        {:park, "CI is #{other} before promotion"}
    end
  end

  defp park(run, d, reason, ops) do
    saved =
      save!(
        run,
        d
        |> Map.drop(~w(inflight errors))
        |> Map.merge(%{
          "step" => "parked",
          "parked_at" => d["step"],
          "reason" => FactoryOps.clean(reason, 500)
        })
      )

    ops.notify.(
      "#{saved["issue"]} is parked",
      "#{saved["reason"]} Next: factory show #{saved["issue"]}"
    )

    saved
  end

  defp save!(run, d),
    do:
      FactoryOps.write!(
        Path.join(run, "delivery.json"),
        Map.put(d, "updated", DateTime.to_iso8601(DateTime.utc_now()))
      )

  defp now, do: System.os_time(:second)

  # --- Live operations ---

  def live_ops(queue) do
    # Choose once per run, so the review uses the reviewer that was cleared.
    %{
      screen: &screen!/1,
      commit: &FactoryRun.commit_unattended!/3,
      publish: fn run, evidence ->
        {plan, approval} = FactoryRun.save_publication!(run, evidence)
        FactoryPublish.publish!(plan, approval)
      end,
      ci: fn run ->
        run |> FactoryRun.publication!(nil) |> elem(0) |> FactoryPublish.ci_status!()
      end,
      review_wait: fn run ->
        choice = choose(queue, run)
        Process.put({__MODULE__, run}, choice)
        review_wait?(queue, choice.reviewer)
      end,
      review: fn run -> review!(queue, run, Process.delete({__MODULE__, run})) end,
      post: fn run, approval -> review_loop!(["post", run, approval])["decision"] end,
      repair_wait: fn run ->
        choice = FactoryRepair.choose(queue, FactoryOps.read(Path.join(run, "run.json")) || %{})
        Process.put({FactoryRepair, run}, choice)
        match?({:wait, _}, choice)
      end,
      repair: fn run, n, adopted -> repair!(queue, run, n, adopted) end,
      fix: &FactoryRepair.commit!/4,
      push: fn run ->
        {plan, approval} = FactoryRun.save_publication!(run, nil)
        FactoryPublish.publish_repair!(plan, approval)
      end,
      followup: fn run, pr, why ->
        with_file(run, JSON.encode!(%{"pr" => pr, "why" => why}), fn facts ->
          node!(["review-followup.mjs", "create", run, facts])
        end)
      end,
      promote: fn run ->
        {plan, _} = FactoryRun.publication!(run, nil)
        FactoryRun.deliver_review!(run, plan, FactoryRun.saved_publication(run)["approval"])
      end,
      notify: notifier(queue)
    }
  end

  # Lead each notification with the issue title recorded at dispatch.
  def notifier(queue, notify \\ &FactoryOps.notify/2) do
    fn subject, body ->
      issue = subject |> String.split(" ") |> hd()

      title =
        Enum.find_value(FactoryQueue.dispatches(queue), &(&1["issue"] == issue && &1["title"]))

      notify.(subject, if(title, do: "#{title}. #{body}", else: body))
    end
  end

  defp repair!(queue, run, n, adopted) do
    choice =
      Process.delete({FactoryRepair, run}) ||
        FactoryRepair.choose(queue, FactoryOps.read(Path.join(run, "run.json")) || %{})

    case choice do
      {:wait, why} ->
        {:gave_up, "No worker was available for a repair. #{why}"}

      choice ->
        # Confirm the base, the draft and its head before spending a worker.
        {plan, _} = FactoryRun.publication!(run, nil)

        unless FactoryPublish.ci_status!(plan) == :passed and
                 FactoryPublish.reviewable_pr!(plan) == :draft,
               do: raise("The PR is no longer a draft with passing CI")

        brief = node!(["review-followup.mjs", "brief", run])

        screen = fn diff ->
          case with_file(run, diff, &node!(["delivery-screen.mjs", "screen", &1])) do
            %{"ok" => true} -> nil
            %{"reason" => reason} -> reason
          end
        end

        FactoryRepair.run!(queue, run, n, choice, brief, screen, adopted: adopted)
    end
  end

  defp screen!(run) do
    {state, _} = FactoryRun.validate_run!(run)
    review = FactoryOps.read(Path.join(run, "operator-review.json")) || %{}
    if review["access_request"], do: raise("The worker asked for access")
    FactoryCommit.verify_unattended_git!(state["workspace"])
    {diff, digest} = FactoryRun.snapshot!(run)

    case with_file(run, diff, &node!(["delivery-screen.mjs", "screen", &1])) do
      %{"ok" => true} -> :ok
      %{"reason" => reason} -> raise "Needs manual review: #{reason}"
    end

    {digest, FactoryOps.commit_message(diff, state["issue_key"], issue!(state)["title"] || "")}
  end

  def review_wait?(queue, reviewer \\ FactoryModels.reviewer()) do
    case reviewer do
      :hosted -> FactoryQueue.deferral(queue) != nil
      {:codex, _} -> FactoryQueue.deferral(queue) != nil
      {:grok, _} -> FactoryUsage.deferral(queue, "grok") != nil
      {:local, _} -> false
      {:wait, _} -> true
    end
  end

  # Pick this run's reviewer. `move` explains a switch to the local fallback.
  def choose(queue, run, opts \\ []) do
    reviewer = FactoryModels.reviewer(opts)
    plain = %{reviewer: reviewer, move: nil, spare: nil, resume: false, harness: "codex"}

    config =
      try do
        FactoryModels.load!(opts[:path] || FactoryModels.path())
      rescue
        _ -> %{fallback: nil, review_harness: "codex"}
      end

    harness = config.review_harness
    plain = %{plain | harness: harness}
    spare = config.fallback && FactoryModels.fallback_model(config)
    ledger = run && FactoryOps.read(Path.join(run, "independent-review.json"))
    cloud? = reviewer == :hosted or match?({:codex, _}, reviewer) or harness == "grok"

    cond do
      match?(%{"rounds" => [_ | _], "reviewer" => _}, ledger) ->
        pinned(queue, ledger, config, spare, plain, opts)

      match?(%{"rounds" => [], "handoffs" => [%{"to" => _}]}, ledger) ->
        [%{"to" => model}] = ledger["handoffs"]

        choice =
          if model == spare,
            do: FactoryModels.qualified(model, opts),
            else: {:wait, "The fallback reviewer #{model} is no longer configured."}

        %{plain | reviewer: choice, resume: true}

      not cloud? or (is_nil(spare) and harness != "grok") ->
        plain

      true ->
        answer = FactoryUsage.check(queue, harness, Keyword.put(opts, :cutoffs, config.cutoffs))

        cond do
          FactoryUsage.available?(answer) ->
            %{plain | spare: spare}

          is_nil(spare) ->
            %{plain | reviewer: {:wait, answer["reason"]}}

          true ->
            move = FactoryQueue.record(answer)

            case FactoryModels.qualified(spare, opts) do
              {:wait, why} -> %{plain | reviewer: {:wait, "#{move["reason"]} #{why}"}}
              local -> %{plain | reviewer: local, move: move}
            end
        end
    end
  end

  # Later rounds keep the recorded reviewer. A cloud reviewer out of usage may
  # move once to the local fallback.
  defp pinned(queue, %{"reviewer" => model} = ledger, config, spare, plain, opts) do
    harness = ledger["harness"] || "codex"
    plain = %{plain | harness: harness}

    if harness == "ollama" do
      %{plain | reviewer: FactoryModels.qualified(model, opts)}
    else
      reviewer =
        if harness == "grok", do: FactoryModels.grok_qualified(model, opts), else: {:codex, model}

      spare = if is_nil(ledger["handoffs"]) and is_nil(ledger["fallback"]), do: spare

      if is_nil(spare) and harness == "codex" do
        %{plain | reviewer: reviewer}
      else
        answer = FactoryUsage.check(queue, harness, Keyword.put(opts, :cutoffs, config.cutoffs))

        choice =
          cond do
            FactoryUsage.available?(answer) -> %{plain | reviewer: reviewer}
            is_nil(spare) -> %{plain | reviewer: {:wait, answer["reason"]}}
            true -> nil
          end

        choice ||
          case FactoryModels.qualified(spare, opts) do
            {:wait, why} -> %{plain | reviewer: {:wait, "#{answer["reason"]} #{why}"}}
            local -> %{plain | reviewer: local, move: FactoryQueue.record(answer)}
          end
      end
    end
  end

  defp move_env(nil), do: [{"FACTORY_REVIEW_FALLBACK", nil}]

  defp move_env(move),
    do: [{"FACTORY_REVIEW_FALLBACK", JSON.encode!(Map.take(move, ~w(from reason until)))}]

  defp review!(queue, run, choice) do
    reviewer = [@loop | FactoryModels.reviewer_env(choice.reviewer, [])] ++ move_env(choice.move)
    handoff = [{"FACTORY_REVIEW_HANDOFF", if(choice.spare, do: "1")}]

    review = fn ->
      FactoryOps.awake(fn -> node!(["review-loop.mjs", "run", run], reviewer ++ handoff) end)
    end

    repairs = (read(run) || %{})["repairs"]

    cond do
      repairs ->
        prepare_repair!(run, repairs)
        if choice.move, do: node!(["review-loop.mjs", "move", run], reviewer)
        review.()

      choice.resume ->
        review.()

      true ->
        first_review!(queue, run, choice, review)
    end
  end

  defp prepare_repair!(run, n) do
    FactoryRun.validate_run!(run)
    facts = FactoryRepair.facts!(run, n)
    with_file(run, JSON.encode!(facts), &node!(["delivery-screen.mjs", "prepare", run, &1]))
  end

  defp first_review!(queue, run, choice, review) do
    prepare_review!(run)

    case review.() do
      %{"decision" => "interrupted", "attempt" => attempt} ->
        settle(queue, run, attempt, choice.spare, harness: choice.harness)

      result ->
        result
    end
  end

  # After a failed cloud review, switch only when a fresh reading confirms the limit.
  def settle(queue, run, attempt, spare, opts \\ []) do
    loop = opts[:loop] || (&node!/2)
    config = FactoryModels.load!(opts[:path] || FactoryModels.path())
    harness = opts[:harness] || "codex"
    answer = FactoryUsage.check(queue, harness, [fresh: true, cutoffs: config.cutoffs] ++ opts)

    if FactoryUsage.limited?(answer) do
      env =
        FactoryModels.reviewer_env({:local, spare}, opts) ++ move_env(FactoryQueue.record(answer))

      loop.(["review-loop.mjs", "handoff", run, attempt], env)
    else
      loop.(["review-loop.mjs", "abandon", run, attempt], [])
    end
  end

  defp prepare_review!(run) do
    if File.exists?(Path.join(run, "independent-review.json")),
      do: raise("This run already had an independent review")

    {state, _} = FactoryRun.validate_run!(run)
    outcome = FactoryOps.read(Path.join(state["work"], ".factory-outcome.json")) || %{}
    session = outcome["session_id"] || raise("The worker session is unknown")
    home = state["codex_home"] || System.get_env("CODEX_HOME")

    facts = %{
      "criteria" => issue!(state)["description"],
      "builder" => String.slice(session, 0, 36),
      "model" =>
        state["model"] || FactoryOps.session_model(FactoryOps.session_file(home, session)) ||
          "codex"
    }

    with_file(run, JSON.encode!(facts), &node!(["delivery-screen.mjs", "prepare", run, &1]))
  end

  defp review_loop!(args), do: node!(["review-loop.mjs" | args])

  defp issue!(state), do: node!(["factory-preflight.mjs", "--description", state["issue_id"]])

  defp node!([script | args], env \\ []) do
    case System.cmd("node", [Path.join(__DIR__, script) | args],
           stderr_to_stdout: true,
           env: env
         ) do
      {output, 0} -> JSON.decode!(output)
      {output, _} -> raise String.trim(output)
    end
  end

  defp with_file(run, content, fun) do
    path = Path.join(run, "delivery-input.tmp")
    File.write!(path, content)
    File.chmod!(path, 0o600)

    try do
      fun.(path)
    after
      File.rm(path)
    end
  end
end

if System.get_env("FACTORY_DELIVER_TEST") != "1" do
  try do
    case System.argv() do
      ["tick"] ->
        FactoryRun.codex_home!()

        for {_, d} <- FactoryDeliver.tick(FactoryQueue.directory()),
            do: IO.puts("#{d["issue"]}: #{d["step"]} #{d["reason"]}")

      _ ->
        raise "Use tick."
    end
  rescue
    error ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
