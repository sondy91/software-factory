defmodule FactoryPublish do
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @sha ~r/\A[0-9a-f]{40}\z/
  @repo ~r/\A[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+\z/
  @issue_url ~r/\Ahttps:\/\/linear\.app\/austins-personal-workspace\/issue\/(AS-[0-9]+)(?:\/[a-z0-9-]+)?\z/

  def prepare!(opts, run \\ &run!/3) do
    %{
      workspace: workspace,
      issue_id: issue_id,
      issue_url: issue_url,
      repo: repo,
      base: base,
      base_sha: base_sha,
      commit: commit,
      evidence: evidence
    } = opts

    issue = if is_binary(issue_url), do: Regex.run(@issue_url, issue_url)

    unless ((is_binary(workspace) and valid?(@uuid, issue_id) and valid?(@repo, repo) and
               valid?(@sha, base_sha) and valid?(@sha, commit) and issue) && is_binary(base)) and
             is_binary(evidence) and String.trim(evidence) != "" do
      raise "Provide a workspace, selected issue UUID and URL, GitHub owner/repo, base, full SHAs and reviewed evidence"
    end

    git = fn args -> run.("git", ["-C", workspace | args], []) |> String.trim() end
    branch = "factory-eval/#{issue_id}"

    unless git.(["check-ref-format", "--branch", base]) == base and base != branch,
      do: raise("Invalid target branch")

    unless git.(["branch", "--show-current"]) == branch and git.(["rev-parse", "HEAD"]) == commit,
      do: raise("Worker branch or commit does not match")

    unless git.(["status", "--porcelain=v1", "--untracked-files=all"]) == "",
      do: raise("Workspace must be clean")

    # `earlier` lists the commits before the tip of an automatic repair series.
    earlier = Map.get(opts, :earlier, [])

    unless is_list(earlier) and length(earlier) <= 2 and Enum.all?(earlier, &valid?(@sha, &1)),
      do: raise("Invalid repair series")

    if earlier == [] do
      unless git.(["rev-list", "--parents", "-n", "1", commit]) == "#{commit} #{base_sha}",
        do: raise("Expected exactly one commit on the recorded base")

      if git.(["rev-parse", "HEAD^{tree}"]) == git.(["rev-parse", "HEAD^1^{tree}"]),
        do: raise("Commit contains no changes")
    else
      series = earlier ++ [commit]
      expected = Enum.zip_with(series, [base_sha | series], &"#{&1} #{&2}")

      unless String.split(
               git.(["rev-list", "--reverse", "--parents", "#{base_sha}..#{commit}"]),
               "\n"
             ) ==
               expected,
             do: raise("Repair commits do not form one line on the recorded base")

      trees = Enum.map([base_sha | series], &git.(["rev-parse", &1 <> "^{tree}"]))

      if List.last(trees) == hd(trees) or
           Enum.any?(Enum.chunk_every(trees, 2, 1, :discard), fn [a, b] -> a == b end),
         do: raise("Commit contains no changes")
    end

    title = "Factory handoff for #{Enum.at(issue, 1)}"

    body = body(issue_url, commit, earlier, evidence)

    plan = %{
      workspace: Path.expand(workspace),
      repo: repo,
      base: base,
      base_sha: base_sha,
      commit: commit,
      branch: branch,
      title: title,
      body: body
    }

    # Plans without repairs keep their original shape and approval hash.
    plan =
      if earlier == [] do
        plan
      else
        previous = List.last(earlier)

        Map.merge(plan, %{
          previous: previous,
          previous_body: body(issue_url, previous, Enum.drop(earlier, -1), evidence)
        })
      end

    {plan, hash(plan)}
  end

  defp body(issue_url, commit, earlier, evidence) do
    repairs =
      if earlier == [],
        do: "",
        else:
          "Earlier commits in this repair series: " <>
            Enum.map_join(earlier, ", ", &"`#{&1}`") <> "\n\n"

    "Linear issue: #{issue_url}\n\nOperator-created commit: `#{commit}`\n\n#{repairs}## Operator-reviewed test evidence\n\n#{String.trim(evidence)}\n"
  end

  # Fast-forward the open draft by one repair commit and point its body at it.
  def publish_repair!(%{previous: previous} = plan, approval, run \\ &run!/3, pause \\ 3_000) do
    unless is_binary(approval) and approval == hash(plan),
      do: raise("Approval does not match the reviewed plan")

    git = fn args -> run.("git", ["-C", plan.workspace | args], []) |> String.trim() end

    unless git.(["branch", "--show-current"]) == plan.branch and
             git.(["rev-parse", "HEAD"]) == plan.commit and
             git.(["status", "--porcelain=v1", "--untracked-files=all"]) == "",
           do: raise("Local branch or workspace changed after preview")

    remote = "git@github.com:#{plan.repo}.git"
    ref = "refs/heads/#{plan.branch}"
    before = %{plan | commit: previous, body: plan.previous_body}
    check_base!(git, remote, plan)

    unless remote_ref!(git, remote, ref) == previous,
      do: raise("Remote branch differs from the reviewed commit; reconcile manually")

    url = draft!(run, before)
    git.(["push", remote, "#{plan.commit}:#{ref}"])

    unless remote_ref!(git, remote, ref) == plan.commit,
      do: raise("Remote branch does not match after push; reconcile manually")

    # GitHub shows the new head on the PR a few seconds after the push.
    await_head!(run, %{before | commit: plan.commit}, url, 10, pause)
    run.("gh", ["pr", "edit", url, "--repo", plan.repo, "--body-file", "-"], input: plan.body)
    check_base!(git, remote, plan)

    unless draft!(run, plan) == url,
      do: raise("The repaired PR could not be verified; reconcile manually")

    url
  end

  defp draft!(run, plan) do
    case existing_prs!(run, plan) do
      [url] -> url
      _ -> raise "The draft PR is no longer open"
    end
  end

  defp await_head!(run, plan, url, tries, pause) do
    case draft!(run, plan) do
      ^url -> :ok
      _ -> raise "The repaired PR could not be verified; reconcile manually"
    end
  rescue
    error in RuntimeError ->
      if tries <= 1, do: reraise(error, __STACKTRACE__)
      Process.sleep(pause)
      await_head!(run, plan, url, tries - 1, pause)
  end

  def publish!(plan, approval, run \\ &run!/3) do
    unless is_binary(approval) and approval == hash(plan),
      do: raise("Approval does not match the reviewed plan")

    if Map.has_key?(plan, :previous),
      do: raise("A repair series is published only by automatic delivery")

    git = fn args -> run.("git", ["-C", plan.workspace | args], []) |> String.trim() end

    unless git.(["branch", "--show-current"]) == plan.branch and
             git.(["rev-parse", "HEAD"]) == plan.commit and
             git.(["status", "--porcelain=v1", "--untracked-files=all"]) == "",
           do: raise("Local branch or workspace changed after preview")

    remote = "git@github.com:#{plan.repo}.git"
    check_base!(git, remote, plan)
    prs = existing_prs!(run, plan)
    current = remote_ref!(git, remote, "refs/heads/#{plan.branch}")

    cond do
      current == plan.commit ->
        :ok

      current == nil and prs == [] ->
        git.(["push", remote, "#{plan.commit}:refs/heads/#{plan.branch}"])

      true ->
        raise "Remote branch or PR differs from the reviewed plan; reconcile manually"
    end

    unless remote_ref!(git, remote, "refs/heads/#{plan.branch}") == plan.commit,
      do: raise("Remote branch does not match after push; reconcile manually")

    check_base!(git, remote, plan)

    case existing_prs!(run, plan) do
      [url] ->
        url

      [] ->
        # Supply the exact reviewed body via stdin; no shell, temporary file or secret is needed.
        run.(
          "gh",
          [
            "pr",
            "create",
            "--repo",
            plan.repo,
            "--base",
            plan.base,
            "--head",
            plan.branch,
            "--draft",
            "--title",
            plan.title,
            "--body-file",
            "-"
          ],
          input: plan.body
        )

        case existing_prs!(run, plan) do
          [url] -> url
          _ -> raise "PR creation could not be verified; reconcile before retrying"
        end

      _ ->
        raise "Multiple PRs found; reconcile manually"
    end
  end

  def reviewable_pr!(plan, run \\ &run!/3) do
    case existing_prs!(run, plan, false) do
      [url] ->
        view = pr_state!(run, plan, url)

        if view.draft do
          :draft
        else
          if checks_passed?(view.checks), do: {:ok, url}, else: :pending
        end

      _ ->
        raise "Publish the reviewed draft before synchronizing Linear"
    end
  end

  # Promote only a draft whose exact head and base still match and whose
  # required checks pass. Already-ready PRs are verified, not re-promoted,
  # so an interrupted promotion retry never repeats the write. Draft
  # promotion requires the approval hash of the reviewed plan.
  def promote!(plan, approval \\ nil, run \\ &run!/3) do
    case existing_prs!(run, plan, false) do
      [url] ->
        view = pr_state!(run, plan, url)

        cond do
          not view.draft ->
            if checks_passed?(view.checks), do: {:ok, url}, else: :pending

          is_nil(approval) ->
            :pending

          approval != hash(plan) ->
            raise "Promotion requires approval of the reviewed plan"

          not checks_passed?(view.checks) ->
            :pending

          true ->
            run.("gh", ["pr", "ready", url, "--repo", plan.repo], [])
            promoted = pr_state!(run, plan, url)

            if not promoted.draft and checks_passed?(promoted.checks) do
              {:ok, url}
            else
              :pending
            end
        end

      _ ->
        raise "Publish the reviewed draft before synchronizing Linear"
    end
  end

  # One non-blocking look at CI for the exact published head and base.
  def ci_status!(plan, run \\ &run!/3) do
    git = fn args -> run.("git", ["-C", plan.workspace | args], []) |> String.trim() end
    check_base!(git, "git@github.com:#{plan.repo}.git", plan)

    case existing_prs!(run, plan, false) do
      [url] ->
        checks = pr_state!(run, plan, url).checks || []

        cond do
          Enum.any?(checks, &failed_check?/1) -> :failed
          checks_passed?(checks) -> :passed
          true -> :pending
        end

      _ ->
        raise "The published PR is no longer open"
    end
  end

  defp failed_check?(%{"status" => "COMPLETED"} = check), do: not passed_check?(check)
  defp failed_check?(%{"state" => state}), do: state in ["FAILURE", "ERROR"]
  defp failed_check?(_), do: false

  defp pr_state!(run, plan, url) do
    json =
      run.(
        "gh",
        [
          "pr",
          "view",
          url,
          "--repo",
          plan.repo,
          "--json",
          "headRefOid,statusCheckRollup,isDraft,baseRefOid"
        ],
        []
      )

    %{
      "headRefOid" => commit,
      "statusCheckRollup" => checks,
      "isDraft" => draft,
      "baseRefOid" => base
    } = JSON.decode!(json)

    unless commit == plan.commit, do: raise("PR head changed before review synchronization")

    unless base == plan.base_sha and is_boolean(draft),
      do: raise("PR base changed or draft state missing")

    %{head: commit, checks: checks, draft: draft, base: base}
  end

  defp checks_passed?(checks),
    do:
      is_list(checks) and Enum.any?(checks, &quality_passed?/1) and
        Enum.all?(checks, &passed_check?/1)

  defp quality_passed?(%{
         "name" => "Repository quality",
         "status" => "COMPLETED",
         "conclusion" => "SUCCESS"
       }),
       do: true

  defp quality_passed?(_), do: false

  defp passed_check?(%{"status" => "COMPLETED", "conclusion" => result}),
    do: result in ["SUCCESS", "NEUTRAL", "SKIPPED"]

  defp passed_check?(%{"state" => "SUCCESS"}), do: true
  defp passed_check?(_), do: false

  defp existing_prs!(run, plan, require_draft \\ true) do
    output =
      run.(
        "gh",
        [
          "pr",
          "list",
          "--repo",
          plan.repo,
          "--head",
          plan.branch,
          "--state",
          "open",
          "--json",
          "url,isDraft,baseRefName,headRefOid,headRepository,headRepositoryOwner,title",
          "--jq",
          ".[] | [.url, (.isDraft | tostring), .baseRefName, .headRefOid, .headRepositoryOwner.login, .headRepository.name, .title] | @tsv"
        ],
        []
      )

    rows = output |> String.split("\n", trim: true) |> Enum.map(&String.split(&1, "\t"))

    case rows do
      [] ->
        []

      [[url, draft, base, sha, owner, repo, title]]
      when (draft == "true" or (draft == "false" and not require_draft)) and base == plan.base and
             sha == plan.commit and title == plan.title ->
        unless String.downcase("#{owner}/#{repo}") == String.downcase(plan.repo) and
                 String.starts_with?(url, "https://github.com/#{plan.repo}/pull/") and
                 String.trim(
                   run.(
                     "gh",
                     ["pr", "view", url, "--repo", plan.repo, "--json", "body", "--jq", ".body"],
                     []
                   )
                 ) == String.trim(plan.body),
               do: raise("Existing draft PR body does not match the reviewed plan")

        [url]

      _ ->
        raise "Existing PR is not the matching draft for this commit and base; reconcile manually"
    end
  end

  defp check_base!(git, remote, plan) do
    unless remote_ref!(git, remote, "refs/heads/#{plan.base}") == plan.base_sha,
      do: raise("Remote base has changed; review the new base before publishing")
  end

  defp remote_ref!(git, remote, ref) do
    case String.split(git.(["ls-remote", "--refs", remote, ref]), "\n", trim: true) do
      [] ->
        nil

      [line] ->
        case String.split(line, "\t") do
          [sha, ^ref] -> sha
          _ -> raise "Unexpected remote reference response"
        end

      _ ->
        raise "Multiple remote references returned"
    end
  end

  # Approvals outlive the process, so the encoding must not depend on atom order.
  defp hash(plan),
    do:
      :crypto.hash(:sha256, :erlang.term_to_binary(plan, [:deterministic]))
      |> Base.encode16(case: :lower)

  defp valid?(regex, value) when is_binary(value), do: Regex.match?(regex, value)
  defp valid?(_, _), do: false

  defp run!(cmd, args, opts) do
    # System.cmd does not accept input; gh consumes an explicitly created private body file below.
    {input, opts} = Keyword.pop(opts, :input)

    if input do
      path =
        Path.join(
          System.tmp_dir!(),
          "factory-pr-#{System.unique_integer([:positive, :monotonic])}"
        )

      try do
        File.write!(path, input, [:exclusive])
        File.chmod!(path, 0o600)
        run!(cmd, Enum.map(args, fn x -> if x == "-", do: path, else: x end), opts)
      after
        File.rm(path)
      end
    else
      case System.cmd(cmd, args, Keyword.put(opts, :stderr_to_stdout, true)) do
        {output, 0} ->
          output

        {_, status} ->
          raise "#{cmd} failed (exit #{status}); reconcile remote state before retrying"
      end
    end
  end
end

if System.get_env("FACTORY_PUBLISH_TEST") != "1" do
  {options, rest, invalid} =
    OptionParser.parse(System.argv(),
      strict: [
        workspace: :string,
        issue_id: :string,
        issue_url: :string,
        repo: :string,
        base: :string,
        base_sha: :string,
        commit: :string,
        evidence: :string,
        approve: :string
      ]
    )

  try do
    if rest != [] or invalid != [], do: raise("Unexpected arguments")

    opts =
      Map.new(
        [:workspace, :issue_id, :issue_url, :repo, :base, :base_sha, :commit, :evidence],
        &{&1, options[&1]}
      )

    {plan, digest} = FactoryPublish.prepare!(opts)

    if options[:approve] do
      IO.puts("Draft PR: #{FactoryPublish.publish!(plan, options[:approve])}")
    else
      IO.puts(
        "Repository: #{plan.repo}\nBranch: #{plan.branch}\nBase: #{plan.base} #{plan.base_sha}\nCommit: #{plan.commit}\nTitle: #{plan.title}\n\n#{plan.body}\nApproval SHA-256: #{digest}"
      )
    end
  rescue
    e ->
      IO.puts(:stderr, Exception.message(e))
      System.halt(1)
  end
end
