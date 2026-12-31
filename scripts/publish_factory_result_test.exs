System.put_env("FACTORY_PUBLISH_TEST", "1")
Code.require_file("publish_factory_result.exs", __DIR__)
ExUnit.start()

defmodule FactoryPublishTest do
  use ExUnit.Case, async: false
  @issue "1179832d-62b7-4a9a-98ce-8c5ffb185d47"
  @repo "sondy91/software-factory"

  setup do
    root = Path.join(System.tmp_dir!(), "factory-publish-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    git(root, ["init", "-q"])
    git(root, ["config", "user.name", "Test"])
    git(root, ["config", "user.email", "test@example.com"])
    File.write!(Path.join(root, "task"), "before\n")
    git(root, ["add", "."])
    git(root, ["commit", "-qm", "chore: baseline"])
    base = String.trim(git(root, ["rev-parse", "HEAD"]))
    git(root, ["switch", "-qc", "factory-eval/#{@issue}"])
    File.write!(Path.join(root, "task"), "after\n")
    git(root, ["add", "."])
    git(root, ["commit", "-qm", "docs: task"])
    commit = String.trim(git(root, ["rev-parse", "HEAD"]))

    {:ok, state} =
      Agent.start_link(fn ->
        %{base: base, head: nil, pr: nil, pushes: 0, creates: 0, ready: false}
      end)

    opts = %{
      workspace: root,
      issue_id: @issue,
      issue_url: "https://linear.app/austins-personal-workspace/issue/AS-61/task",
      repo: @repo,
      base: "main",
      base_sha: base,
      commit: commit,
      evidence: "QA passed"
    }

    %{opts: opts, state: state, runner: runner(state)}
  end

  test "previews without writes, publishes once, then reconciles the existing draft", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    assert Agent.get(c.state, & &1.pushes) == 0

    assert_raise RuntimeError, ~r/Approval/, fn ->
      FactoryPublish.publish!(plan, String.duplicate("0", 64), c.runner)
    end

    url = FactoryPublish.publish!(plan, digest, c.runner)
    assert url == "https://github.com/#{@repo}/pull/42"
    assert FactoryPublish.publish!(plan, digest, c.runner) == url
    assert Agent.get(c.state, &{&1.pushes, &1.creates}) == {1, 1}
  end

  test "a repair fast-forwards the same draft once and updates its body", c do
    {first, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    url = FactoryPublish.publish!(first, digest, c.runner)
    tip = repair(c, "fixed\n")
    opts = Map.merge(c.opts, %{commit: tip, earlier: [c.opts.commit]})
    {plan, approval} = FactoryPublish.prepare!(opts, c.runner)
    assert plan.previous == c.opts.commit and plan.previous_body == first.body
    assert plan.body =~ "Operator-created commit: `#{tip}`"
    assert plan.body =~ "Earlier commits in this repair series: `#{c.opts.commit}`"

    assert_raise RuntimeError, ~r/only by automatic delivery/, fn ->
      FactoryPublish.publish!(plan, approval, c.runner)
    end

    assert_raise RuntimeError, ~r/Approval/, fn ->
      FactoryPublish.publish_repair!(plan, digest, c.runner, 0)
    end

    # GitHub shows the old head for a moment after the push.
    {:ok, lag} = Agent.start_link(fn -> 2 end)

    runner = fn
      "gh", ["pr", "list" | _] = args, options ->
        Agent.update(c.state, fn s ->
          if s.head == tip and Agent.get_and_update(lag, &{&1, &1 - 1}) <= 0,
            do: put_in(s.pr.commit, tip),
            else: s
        end)

        c.runner.("gh", args, options)

      "gh", ["pr", "edit", ^url, "--repo", @repo, "--body-file", "-"], options ->
        Agent.update(c.state, &put_in(&1.pr.body, options[:input]))
        ""

      command, args, options ->
        c.runner.(command, args, options)
    end

    assert FactoryPublish.publish_repair!(plan, approval, runner, 0) == url
    assert Agent.get(c.state, &{&1.head, &1.pr.body}) == {tip, plan.body}

    # A second attempt finds the branch moved and writes nothing.
    assert_raise RuntimeError, ~r/Remote branch differs/, fn ->
      FactoryPublish.publish_repair!(plan, approval, runner, 0)
    end

    assert Agent.get(c.state, &{&1.pushes, &1.creates}) == {2, 1}
  end

  test "a repair series must be one short line of real changes", c do
    tip = repair(c, "fixed\n")
    prepare = &FactoryPublish.prepare!(Map.merge(c.opts, %{commit: tip, earlier: &1}), c.runner)

    assert_raise RuntimeError, ~r/exactly one commit/, fn -> prepare.([]) end
    assert_raise RuntimeError, ~r/one line/, fn -> prepare.([c.opts.base_sha]) end

    assert_raise RuntimeError, ~r/Invalid repair series/, fn ->
      prepare.(List.duplicate(tip, 3))
    end

    {plan, approval} = prepare.([c.opts.commit])

    Agent.update(
      c.state,
      &%{&1 | head: c.opts.commit, pr: %{body: "edited", commit: c.opts.commit}}
    )

    assert_raise RuntimeError, ~r/body does not match/, fn ->
      FactoryPublish.publish_repair!(plan, approval, c.runner, 0)
    end

    assert Agent.get(c.state, & &1.pushes) == 0

    undone = repair(c, "before\n")
    opts = Map.merge(c.opts, %{commit: undone, earlier: [c.opts.commit, tip]})
    assert_raise RuntimeError, ~r/no changes/, fn -> FactoryPublish.prepare!(opts, c.runner) end
  end

  defp repair(c, text) do
    File.write!(Path.join(c.opts.workspace, "task"), text)
    git(c.opts.workspace, ["commit", "-qam", "fix: repair"])
    String.trim(git(c.opts.workspace, ["rev-parse", "HEAD"]))
  end

  test "approval hash is stable across processes", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    encoded = :erlang.term_to_binary(plan, [:deterministic])
    assert digest == :crypto.hash(:sha256, encoded) |> Base.encode16(case: :lower)
  end

  test "rejects a changed base or unexpected remote branch before push", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    Agent.update(c.state, &%{&1 | base: String.duplicate("1", 40)})

    assert_raise RuntimeError, ~r/Remote base/, fn ->
      FactoryPublish.publish!(plan, digest, c.runner)
    end

    Agent.update(c.state, &%{&1 | base: c.opts.base_sha, head: String.duplicate("2", 40)})

    assert_raise RuntimeError, ~r/Remote branch/, fn ->
      FactoryPublish.publish!(plan, digest, c.runner)
    end

    assert Agent.get(c.state, & &1.pushes) == 0
  end

  test "review synchronization requires a matching PR head and passing Quality CI", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    url = FactoryPublish.publish!(plan, digest, c.runner)

    success = %{
      "name" => "Repository quality",
      "status" => "COMPLETED",
      "conclusion" => "SUCCESS"
    }

    view = fn sha, checks, draft, base ->
      fn
        "gh",
        [
          "pr",
          "view",
          ^url,
          "--repo",
          @repo,
          "--json",
          "headRefOid,statusCheckRollup,isDraft,baseRefOid"
        ],
        [] ->
          JSON.encode!(%{
            "headRefOid" => sha,
            "statusCheckRollup" => checks,
            "isDraft" => draft,
            "baseRefOid" => base
          })

        command, args, options ->
          c.runner.(command, args, options)
      end
    end

    runner = fn sha, checks -> view.(sha, checks, false, plan.base_sha) end

    assert FactoryPublish.reviewable_pr!(plan, view.(plan.commit, [success], true, plan.base_sha)) ==
             :draft

    assert_raise RuntimeError, ~r/PR base changed/, fn ->
      FactoryPublish.reviewable_pr!(
        plan,
        view.(plan.commit, [success], false, String.duplicate("f", 40))
      )
    end

    assert FactoryPublish.reviewable_pr!(plan, runner.(plan.commit, [])) == :pending

    ci = &FactoryPublish.ci_status!(plan, view.(plan.commit, &1, true, plan.base_sha))
    assert ci.([]) == :pending
    assert ci.([%{success | "status" => "IN_PROGRESS", "conclusion" => ""}]) == :pending
    assert ci.([%{success | "conclusion" => "FAILURE"}]) == :failed
    assert ci.([success, %{"state" => "ERROR"}]) == :failed
    assert ci.([success]) == :passed
    Agent.update(c.state, &%{&1 | base: String.duplicate("1", 40)})
    assert_raise RuntimeError, ~r/Remote base/, fn -> ci.([success]) end
    Agent.update(c.state, &%{&1 | base: plan.base_sha})

    assert FactoryPublish.reviewable_pr!(
             plan,
             runner.(plan.commit, [%{success | "conclusion" => "FAILURE"}])
           ) == :pending

    assert FactoryPublish.reviewable_pr!(
             plan,
             runner.(plan.commit, [success, %{"state" => "PENDING"}])
           ) == :pending

    assert FactoryPublish.reviewable_pr!(plan, runner.(plan.commit, [success])) == {:ok, url}

    assert_raise RuntimeError, ~r/PR head changed/, fn ->
      FactoryPublish.reviewable_pr!(plan, runner.(String.duplicate("a", 40), [success]))
    end
  end

  test "promotion requires approval and passing checks, then verifies once", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    url = FactoryPublish.publish!(plan, digest, c.runner)

    success = %{
      "name" => "Repository quality",
      "status" => "COMPLETED",
      "conclusion" => "SUCCESS"
    }

    {:ok, ready_calls} = Agent.start_link(fn -> 0 end)

    runner = fn
      "gh", ["pr", "view", ^url, "--repo", @repo, "--json", _, "--jq", _], _ ->
        Agent.get(c.state, & &1.pr.body)

      "gh", ["pr", "ready", ^url, "--repo", @repo], _ ->
        Agent.update(ready_calls, &(&1 + 1))
        Agent.update(c.state, &%{&1 | ready: true})
        ""

      "gh", ["pr", "view", ^url, "--repo", @repo, "--json", _], _ ->
        JSON.encode!(%{
          "headRefOid" => plan.commit,
          "statusCheckRollup" => [success],
          "isDraft" => not Agent.get(c.state, & &1.ready),
          "baseRefOid" => plan.base_sha
        })

      command, args, options ->
        c.runner.(command, args, options)
    end

    # No approval: no write.
    assert_raise RuntimeError, ~r/approval/, fn ->
      FactoryPublish.promote!(plan, String.duplicate("0", 64), runner)
    end

    assert Agent.get(ready_calls, & &1) == 0
    assert FactoryPublish.promote!(plan, digest, runner) == {:ok, url}
    assert Agent.get(ready_calls, & &1) == 1
    # Interrupted-retry path: already ready, verified without a second write.
    assert FactoryPublish.promote!(plan, digest, runner) == {:ok, url}
    assert Agent.get(ready_calls, & &1) == 1
  end

  test "promotion stays pending on failing checks and never signals readiness", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    url = FactoryPublish.publish!(plan, digest, c.runner)

    {:ok, ready_calls} = Agent.start_link(fn -> 0 end)

    runner = fn
      "gh", ["pr", "ready" | _], _ ->
        Agent.update(ready_calls, &(&1 + 1))
        ""

      "gh", ["pr", "view", ^url, "--repo", @repo, "--json", _], _ ->
        JSON.encode!(%{
          "headRefOid" => plan.commit,
          "statusCheckRollup" => [
            %{"name" => "Repository quality", "status" => "COMPLETED", "conclusion" => "FAILURE"}
          ],
          "isDraft" => true,
          "baseRefOid" => plan.base_sha
        })

      command, args, options ->
        c.runner.(command, args, options)
    end

    assert FactoryPublish.promote!(plan, digest, runner) == :pending
    assert Agent.get(ready_calls, & &1) == 0
  end

  test "refuses an existing mismatched PR and dirty local workspace", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)

    Agent.update(
      c.state,
      &%{&1 | head: c.opts.commit, pr: %{body: "wrong", commit: c.opts.commit}}
    )

    assert_raise RuntimeError, ~r/body does not match/, fn ->
      FactoryPublish.publish!(plan, digest, c.runner)
    end

    File.write!(Path.join(c.opts.workspace, "extra"), "unexpected")

    assert_raise RuntimeError, ~r/Workspace must be clean/, fn ->
      FactoryPublish.prepare!(c.opts, c.runner)
    end
  end

  test "reconciles an uncertain PR-create response without a second push or PR", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)

    failing_runner = fn
      "gh", ["pr", "create" | _] = args, options ->
        c.runner.("gh", args, options)
        raise "connection lost after create"

      command, args, options ->
        c.runner.(command, args, options)
    end

    assert_raise RuntimeError, ~r/connection lost/, fn ->
      FactoryPublish.publish!(plan, digest, failing_runner)
    end

    assert FactoryPublish.publish!(plan, digest, c.runner) ==
             "https://github.com/#{@repo}/pull/42"

    assert Agent.get(c.state, &{&1.pushes, &1.creates}) == {1, 1}
  end

  test "rejects local changes after preview", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)
    File.write!(Path.join(c.opts.workspace, "task"), "changed after review\n")

    assert_raise RuntimeError, ~r/changed after preview/, fn ->
      FactoryPublish.publish!(plan, digest, c.runner)
    end

    assert Agent.get(c.state, & &1.pushes) == 0
  end

  test "does not reuse a matching branch from a fork", c do
    {plan, digest} = FactoryPublish.prepare!(c.opts, c.runner)

    runner = fn
      "gh", ["pr", "list" | _], _ ->
        "https://github.com/#{@repo}/pull/42\ttrue\tmain\t#{c.opts.commit}\tanother-owner\tsoftware-factory\tFactory handoff for AS-61\n"

      command, args, options ->
        c.runner.(command, args, options)
    end

    assert_raise RuntimeError, ~r/body does not match/, fn ->
      FactoryPublish.publish!(plan, digest, runner)
    end

    assert Agent.get(c.state, & &1.pushes) == 0
  end

  test "CLI publishes to a local Git remote with a fake gh executable", c do
    remote = c.opts.workspace <> "-remote.git"
    stub = c.opts.workspace <> "-stub"
    File.mkdir_p!(stub)

    on_exit(fn ->
      File.rm_rf!(remote)
      File.rm_rf!(stub)
    end)

    {_, 0} = System.cmd("git", ["init", "--bare", "-q", remote])
    git(c.opts.workspace, ["push", "-q", remote, "#{c.opts.base_sha}:refs/heads/main"])

    git(c.opts.workspace, [
      "config",
      "url.file://#{remote}.insteadOf",
      "git@github.com:#{@repo}.git"
    ])

    executable = Path.join(stub, "gh")

    File.write!(executable, """
    #!/bin/sh
    case "$1 $2" in
      'pr list')
        if test -f "$FACTORY_STUB_DIR/body"; then
          printf 'https://github.com/sondy91/software-factory/pull/42\\ttrue\\tmain\\t%s\\tsondy91\\tsoftware-factory\\tFactory handoff for AS-61\\n' "$FACTORY_STUB_SHA"
        fi ;;
      'pr create')
        while test "$#" -gt 0; do
          if test "$1" = '--body-file'; then shift; cp "$1" "$FACTORY_STUB_DIR/body"; break; fi
          shift
        done
        printf 'https://github.com/sondy91/software-factory/pull/42\\n' ;;
      'pr view') cat "$FACTORY_STUB_DIR/body" ;;
      *) exit 1 ;;
    esac
    """)

    File.chmod!(executable, 0o755)
    script = Path.join(__DIR__, "publish_factory_result.exs")

    args = [
      script,
      "--workspace",
      c.opts.workspace,
      "--issue-id",
      @issue,
      "--issue-url",
      c.opts.issue_url,
      "--repo",
      @repo,
      "--base",
      "main",
      "--base-sha",
      c.opts.base_sha,
      "--commit",
      c.opts.commit,
      "--evidence",
      c.opts.evidence
    ]

    env = [
      {"FACTORY_PUBLISH_TEST", ""},
      {"FACTORY_STUB_DIR", stub},
      {"FACTORY_STUB_SHA", c.opts.commit},
      {"PATH", stub <> ":" <> System.fetch_env!("PATH")}
    ]

    {preview, 0} = System.cmd("elixir", args, env: env, stderr_to_stdout: true)
    [_, digest] = Regex.run(~r/Approval SHA-256: ([0-9a-f]{64})/, preview)

    {result, 0} =
      System.cmd("elixir", args ++ ["--approve", digest], env: env, stderr_to_stdout: true)

    assert result =~ "Draft PR: https://github.com/#{@repo}/pull/42"
    assert File.read!(Path.join(stub, "body")) =~ c.opts.issue_url

    {remote_head, 0} =
      System.cmd("git", ["--git-dir", remote, "rev-parse", "refs/heads/factory-eval/#{@issue}"])

    assert String.trim(remote_head) == c.opts.commit
  end

  defp runner(state) do
    fn
      "git", ["-C", _, "ls-remote", "--refs", _, ref], _ ->
        s = Agent.get(state, & &1)
        sha = if ref == "refs/heads/main", do: s.base, else: s.head
        if sha, do: "#{sha}\t#{ref}\n", else: ""

      "git", ["-C", _, "push", _, refspec], _ ->
        [sha, _] = String.split(refspec, ":")
        Agent.update(state, &%{&1 | head: sha, pushes: &1.pushes + 1})
        ""

      "git", ["-C", root | args], _ ->
        git(root, args)

      "gh", ["pr", "list" | _], _ ->
        case Agent.get(state, & &1.pr) do
          nil ->
            ""

          pr ->
            "https://github.com/#{@repo}/pull/42\ttrue\tmain\t#{pr.commit}\tsondy91\tsoftware-factory\tFactory handoff for AS-61\n"
        end

      "gh", ["pr", "view" | _], _ ->
        Agent.get(state, & &1.pr.body)

      "gh", ["pr", "create" | _], opts ->
        Agent.update(
          state,
          &%{&1 | pr: %{body: opts[:input], commit: &1.head}, creates: &1.creates + 1}
        )

        "https://github.com/#{@repo}/pull/42\n"
    end
  end

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end
