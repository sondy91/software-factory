unless Code.ensure_loaded?(FactoryRunState),
  do: Code.require_file("factory_run_state.exs", __DIR__)

unless Code.ensure_loaded?(FactoryQuest),
  do: Code.require_file("factory_quest.exs", __DIR__)

defmodule FactoryQuestAdapter do
  @moduledoc """
  Authenticated GitHub adapter for quest verification (AS-184).

  Builds `check.completed`, `review.accepted`, and `merge.observed`
  observations from live `gh pr view` output and records them through
  `FactoryQuest.record!`. Every observation carries
  `source: "github"` and `verifier: authenticated_adapter`, so the
  reducer only accepts facts the adapter actually fetched. The PR head
  must equal the outcome's pinned `candidate_sha`; a moved head is
  refused, never re-pinned. Facts already recorded are skipped, so
  re-running the sync is idempotent. Read-only: the adapter never
  writes to GitHub or Linear.
  """

  @conclusions %{"SUCCESS" => "success", "FAILURE" => "failure", "CANCELLED" => "cancelled"}

  @doc "Fetch PR JSON for `outcome` from GitHub via the authenticated `gh` CLI."
  def fetch_pr!(outcome, repo) do
    case System.cmd(
           "gh",
           [
             "pr",
             "view",
             to_string(outcome["pr_number"]),
             "--repo",
             repo,
             "--json",
             "state,mergedAt,mergeCommit,headRefOid,baseRefName,statusCheckRollup,latestReviews"
           ],
           stderr_to_stdout: true,
           env: [
             {"GH_TOKEN", nil},
             {"GITHUB_TOKEN", nil},
             {"GH_PROMPT_DISABLED", "1"}
           ]
         ) do
      {body, 0} ->
        case JSON.decode(body) do
          {:ok, pr} when is_map(pr) -> pr
          _ -> raise "GitHub returned an unreadable PR response"
        end

      _ ->
        raise "Cannot read PR #{outcome["pr_number"]} from GitHub; check authentication"
    end
  end

  @doc """
  Build observations from PR JSON for `outcome`. Raises when the PR
  head is not the pinned candidate. Returns only facts not yet in
  `existing` observations.
  """
  def observations_from_pr(outcome, pr, existing \\ [], opts \\ []) do
    unless pr["headRefOid"] == outcome["candidate_sha"],
      do: raise("PR head #{inspect(pr["headRefOid"])} is not the pinned candidate")

    recorded = recorded_facts(existing)

    checks =
      for check <- outcome["required_checks"],
          entry <- pr["statusCheckRollup"] || [],
          entry["name"] == check["job"],
          entry["status"] == "COMPLETED",
          conclusion when is_binary(conclusion) <- [Map.get(@conclusions, entry["conclusion"])],
          not Map.has_key?(recorded, {"check", check["workflow"], check["job"], conclusion}) do
        observation(
          outcome,
          "check.completed",
          "check:#{check["workflow"]}:#{check["job"]}:#{conclusion}",
          %{
            "kind" => "check_run",
            "repository_id" => outcome["repository_id"],
            "pr_number" => outcome["pr_number"],
            "workflow" => check["workflow"],
            "job" => check["job"],
            "conclusion" => conclusion
          },
          opts
        )
      end

    reviews =
      case Enum.find(pr["latestReviews"] || [], &(&1["state"] == "APPROVED")) do
        %{} = review ->
          if not Map.has_key?(recorded, {"review", "approved"}) do
            [
              observation(
                outcome,
                "review.accepted",
                "review:approved",
                %{
                  "kind" => "github_review",
                  "repository_id" => outcome["repository_id"],
                  "pr_number" => outcome["pr_number"],
                  "criteria_revision" => outcome["criteria_revision"],
                  "decision" => "approved",
                  "review_commit" => get_in(review, ["commit", "oid"])
                },
                opts
              )
            ]
          else
            []
          end

        _ ->
          []
      end

    merges =
      if pr["state"] == "MERGED" and is_binary(pr["mergedAt"]) and
           is_binary(get_in(pr, ["mergeCommit", "oid"])) and
           pr["baseRefName"] == outcome["base_ref"] and
           not Map.has_key?(recorded, {"merge"}) do
        [
          observation(
            outcome,
            "merge.observed",
            "merge:#{get_in(pr, ["mergeCommit", "oid"])}",
            %{
              "kind" => "pull_request_merge",
              "repository_id" => outcome["repository_id"],
              "pr_number" => outcome["pr_number"],
              "base_ref" => outcome["base_ref"],
              "merge_sha" => get_in(pr, ["mergeCommit", "oid"])
            },
            opts
          )
        ]
      else
        []
      end

    checks ++ reviews ++ merges
  end

  @doc "Sync GitHub evidence into the quest attached to `run_dir`."
  def sync!(run_dir, opts \\ []) do
    quest =
      case FactoryQuest.quest(run_dir) do
        {:ok, quest} -> quest
        :error -> raise("No quest attached to this run; attach one first")
      end

    outcome = quest["outcome"]
    pr = Keyword.get_lazy(opts, :pr, fn -> fetch_pr!(outcome, run_repo!(run_dir)) end)

    state =
      case FactoryRunState.load(run_dir) do
        {:ok, state} -> state
        :error -> raise("run-state.json missing or invalid")
      end

    attempt =
      case List.last(state["attempts"] || []) do
        %{"attempt" => number} -> "attempt:#{number}"
        _ -> "attempt:unrecorded"
      end

    results =
      outcome
      |> observations_from_pr(pr, quest["observations"],
        run_id: "run:#{Path.basename(run_dir)}",
        attempt_id: attempt
      )
      |> Enum.map(fn observation ->
        {observation["kind"], FactoryQuest.record!(run_dir, observation, opts)}
      end)

    {:ok, quest} = FactoryQuest.quest(run_dir)
    {:ok, quest, results}
  end

  defp run_repo!(run_dir) do
    case FactoryRunState.load(run_dir) do
      {:ok, %{"repo" => repo}} when is_binary(repo) and repo != "" -> repo
      _ -> raise "run-state.json missing or invalid; select a run first"
    end
  end

  defp recorded_facts(observations) do
    Map.new(
      for observation <- observations do
        case observation["kind"] do
          "check.completed" ->
            evidence = List.first(observation["evidence"] || [])
            {{"check", evidence["workflow"], evidence["job"], evidence["conclusion"]}, true}

          "review.accepted" ->
            evidence = List.first(observation["evidence"] || [])
            {{"review", evidence["decision"]}, true}

          "merge.observed" ->
            {{"merge"}, true}

          _ ->
            {{:other, observation["occurrence_key"]}, true}
        end
      end
    )
  end

  defp observation(outcome, kind, occurrence_key, evidence, opts) do
    %{
      "schema_version" => 1,
      "outcome_id" => outcome["id"],
      "run_id" => Keyword.get(opts, :run_id, "run:adapter"),
      "attempt_id" => Keyword.get(opts, :attempt_id, "attempt:adapter"),
      "candidate_sha" => outcome["candidate_sha"],
      "policy_version" => outcome["policy_version"],
      "event_id" => occurrence_key,
      "kind" => kind,
      "source" => "github",
      "occurrence_key" => occurrence_key,
      "occurred_at" => DateTime.utc_now() |> DateTime.to_iso8601(),
      "recorded_at" => DateTime.utc_now() |> DateTime.to_iso8601(),
      "verifier" => %{"kind" => "authenticated_adapter", "id" => "gh-cli"},
      "evidence" => [evidence]
    }
  end
end
