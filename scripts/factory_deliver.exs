unless Code.ensure_loaded?(FactoryQueue) do
  System.put_env("FACTORY_QUEUE_TEST", "1")
  Code.require_file("factory_queue.exs", __DIR__)
end

defmodule FactoryDeliver do
  @moduledoc """
  Opt-in unattended delivery (ADR 0007). Each tick advances every enrolled run
  by one step. Progress lives in delivery.json; outcome.json is never touched.
  """

  @steps ~w(screen commit publish ci review post promote)
  @writes ~w(commit publish review post promote)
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
            # One review per tick keeps the tick bounded.
            if d["step"] == "review" and reviewed,
              do: {{run, d}, reviewed},
              else: {{run, advance(run, d, ops)}, reviewed or d["step"] == "review"}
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
      if step in @writes and not (step == "review" and ops.review_wait.()),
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
            if next == "done",
              do: ops.notify.("#{saved["issue"]} is ready for review", saved["pr"])
          end)

        {:wait, changes} ->
          save!(run, Map.merge(d, changes))

        {:park, reason} ->
          park(run, d, reason, ops)
      end
    rescue
      error -> park(run, d, "#{step} failed: #{Exception.message(error)}", ops)
    end
  end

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
      %{"decision" => decision, "approval" => approval} = ops.review.(run)
      {:next, "post", %{"decision" => decision, "review_approval" => approval}}
    else
      {:wait, %{}}
    end
  end

  defp step("post", run, d, ops) do
    decision = ops.post.(run, d["review_approval"])

    if decision == "pass" and d["decision"] == "pass",
      do: {:next, "promote", %{}},
      else: {:park, "Independent review decided: #{decision}"}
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

    ops.notify.("#{saved["issue"]} is parked", saved["reason"])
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
      review_wait: fn -> review_wait?(queue) end,
      review: &review!/1,
      post: fn run, approval -> review_loop!(["post", run, approval])["decision"] end,
      promote: fn run ->
        {plan, _} = FactoryRun.publication!(run, nil)
        FactoryRun.deliver_review!(run, plan, FactoryRun.saved_publication(run)["approval"])
      end,
      notify: &FactoryOps.notify/2
    }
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
      {:local, _} -> false
      {:wait, _} -> true
    end
  end

  defp review!(run) do
    reviewer = FactoryModels.reviewer_env(FactoryModels.reviewer(), [])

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
    FactoryOps.awake(fn -> node!(["review-loop.mjs", "run", run], reviewer) end)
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
