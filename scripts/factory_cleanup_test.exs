System.put_env("FACTORY_CLEANUP_TEST", "1")
Code.require_file("factory_cleanup.exs", __DIR__)
ExUnit.start()

defmodule FactoryCleanupTest do
  use ExUnit.Case
  @id "11111111-1111-1111-1111-111111111111"
  @branch "factory-eval/" <> @id
  @repo "sondy91/software-factory"
  defp git(p, args) do
    {out, 0} =
      System.cmd(
        "git",
        ["-C", p, "-c", "user.name=Fixture", "-c", "user.email=test@example.org" | args],
        stderr_to_stdout: true
      )

    String.trim(out)
  end

  # Reconciliation retirement needs ps to prove no process holds the run.
  # Sandboxes that deny ps cannot run it; skip there with the reason.
  defp process_inspection? do
    try do
      match?(
        {_, 0},
        System.cmd("ps", ["-p", to_string(System.pid()), "-o", "stat="], stderr_to_stdout: true)
      )
    rescue
      _ -> false
    end
  end

  defp save(p, data), do: File.write!(p, JSON.encode!(data))
  defp evidence(_, _, run), do: JSON.decode!(File.read!(run <> "/merge.json"))

  defp sweep(c, tokens \\ []),
    do: FactoryCleanup.sweep(c.root, tokens, {fn _ -> true end, &evidence/3}) |> hd()

  setup context do
    {tmp, 0} = System.cmd("pwd", ["-P"], cd: System.tmp_dir!())

    home = Path.join(String.trim(tmp), "cleanup-#{Base.encode16(:crypto.strong_rand_bytes(10))}")

    root =
      if context[:command],
        do: Path.join(home, "Library/Application Support/SoftwareFactory/queue"),
        else: Path.join(home, "queue")

    on_exit(fn -> File.rm_rf!(home) end)
    d = root <> "/dispatches/" <> @id
    r = root <> "/runs/AS-999-1111111111111111"
    p = r <> "/work/AS-999"
    s = r <> "/scratch"
    File.mkdir_p!(d)
    File.mkdir_p!(s)
    File.mkdir_p!(Path.dirname(p))
    repo = if context[:linked], do: s, else: p
    File.mkdir_p!(repo)
    git(repo, ["init", "-b", @branch])
    git(repo, ["commit", "--allow-empty", "-m", "base"])
    base = git(repo, ["rev-parse", "HEAD"])

    unless context[:linked], do: git(p, ["branch", "main", base])

    if context[:linked] do
      git(s, ["config", "factory.issue", @id])
      git(s, ["config", "factory.repository", @repo])
      git(s, ["switch", "--detach"])
      git(s, ["worktree", "add", p, @branch])
    end

    File.write!(p <> "/file", "test")
    git(p, ["add", "file"])
    git(p, ["commit", "-m", "work"])
    tip = git(p, ["rev-parse", "HEAD"])
    save(d <> "/intent.json", %{issue_id: @id, issue: "AS-999", run: r})
    save(d <> "/outcome.json", %{status: "ready_for_review"})

    save(r <> "/run.json", %{
      issue_id: @id,
      issue_key: "AS-999",
      repo: @repo,
      base: "main",
      base_sha: base,
      workspace: p,
      work: Path.dirname(p),
      scratch: s
    })

    save(r <> "/commit.json", %{commit: tip})

    repairs =
      for i <- 1..2, context[:repairs] == true do
        File.write!(p <> "/file", "repair #{i}")
        git(p, ["commit", "-am", "repair #{i}"])
        git(p, ["rev-parse", "HEAD"])
      end

    commits = [tip | repairs]
    tip = List.last(commits)
    if context[:repairs], do: save(r <> "/review-input.json", %{head: tip})

    # Model the publisher's remote in a separate, disposable repository.
    upstream = r <> "/upstream"
    git(r, ["clone", "--no-local", p, upstream])
    git(upstream, ["switch", "-c", "main", base])

    if context[:linked] do
      git(upstream, ["merge", "--no-ff", "-m", "merge", tip])
    else
      git(upstream, ["merge", "--squash", tip])
      git(upstream, ["commit", "-m", "squashed work"])
      refute git(upstream, ["rev-list", "main"]) =~ tip
    end

    merge = git(upstream, ["rev-parse", "main"])

    evidence = %{
      project: "eb5a33c5-cf4e-4c51-8c61-fe60d117b537",
      issue_id: @id,
      issue: "AS-999",
      owner: "5d1cde63-c19f-4de7-b168-031ea547bee4",
      state: "Done",
      blocked: false,
      repo: @repo,
      base: "main",
      branch: @branch,
      pr: 1,
      linked_pr: 1,
      checks: "PASS",
      evidence: true,
      approved_head: tip,
      commits: commits,
      merged: true,
      merge_sha: merge,
      on_main: true
    }

    save(r <> "/merge.json", evidence)
    %{home: home, root: root, d: d, r: r, p: p, s: s, evidence: evidence}
  end

  for linked <- [false, true] do
    @tag command: true, linked: linked
    test "reconciliation command checks live processes and external evidence before retirement linked=#{linked}",
         c do
      if process_inspection?() do
        refs = git(c.r <> "/upstream", ["show-ref"])
        unrelated = c.home <> "/unrelated"
        git(c.home, ["clone", "--no-local", c.r <> "/upstream", unrelated])
        unrelated_head = git(unrelated, ["rev-parse", "HEAD"])
        home = c.home
        tip = c.evidence.approved_head
        release = Path.dirname(c.root) <> "/service/revisions/keep"
        File.mkdir_p!(release)
        File.write!(release <> "/fixture", "keep")

        protected = [
          c.r <> "/local-handoff.json",
          Path.dirname(c.root) <> "/service/revisions/rollback/keep",
          home <> "/shared-tools/keep"
        ]

        for file <- protected do
          File.mkdir_p!(Path.dirname(file))
          File.write!(file, "keep")
        end

        save(home <> "/pr", [
          %{
            number: 1,
            isCrossRepository: false,
            headRefName: @branch,
            headRefOid: tip,
            baseRefName: "main",
            state: "MERGED",
            mergedAt: "2026-01-02T00:00:00Z",
            mergeCommit: %{oid: c.evidence.merge_sha},
            commits: [%{oid: tip}],
            latestReviews: [
              %{state: "APPROVED", commit: %{oid: tip}, submittedAt: "2026-01-01T00:00:00Z"}
            ],
            statusCheckRollup: [
              %{name: "Repository quality", status: "COMPLETED", conclusion: "SUCCESS"}
            ],
            body:
              "Linear issue: https://linear.app/austins-personal-workspace/issue/AS-999\n\nOperator-created commit: `#{tip}`\n\n## Operator-reviewed test evidence\n\nFixture passed"
          }
        ])

        save(home <> "/compare", %{merge_base_commit: %{sha: c.evidence.merge_sha}})

        File.write!(home <> "/gh", ~S"""
        #!/bin/sh
        if [ "$1" = api ]; then cat "$HOME/compare"; else cat "$HOME/pr"; fi
        """)

        File.chmod!(home <> "/gh", 0o700)

        File.write!(home <> "/fixture.mjs", ~S"""
        import fs from 'node:fs';
        globalThis.fetch=async()=>Response.json({data:{issues:{nodes:[JSON.parse(fs.readFileSync(process.env.HOME+"/issue"))]}}});
        """)

        issue = fn state ->
          save(home <> "/issue", %{
            id: @id,
            identifier: "AS-999",
            team: %{id: "55b59153-cdcb-427a-aed2-52a5e1c475bb"},
            project: %{id: c.evidence.project},
            assignee: %{id: c.evidence.owner},
            state: %{name: state},
            inverseRelations: %{nodes: [], pageInfo: %{hasNextPage: false}}
          })
        end

        run = fn ->
          {out, 0} =
            System.cmd("elixir", [Path.join(__DIR__, "factory_cleanup.exs"), "--reconcile"],
              env: [
                {"HOME", home},
                {"PATH", home <> ":" <> System.get_env("PATH")},
                {"NODE_OPTIONS", "--import=" <> home <> "/fixture.mjs"},
                {"LINEAR_API_KEY", "fixture"},
                {"FACTORY_CLEANUP_TEST", nil}
              ]
            )

          JSON.decode!(out)
        end

        issue.("In Progress")
        assert run.()["decision"] == "hold"
        issue.("Done")

        File.open!(c.p <> "/file", [:read], fn _ ->
          assert run.()["reason"] == "active process or process inspection failed"
        end)

        assert File.dir?(c.p)
        result = run.()
        assert result["decision"] == "removed", inspect(result)
        refute File.exists?(c.p)
        assert File.regular?(c.r <> "/commit.json")
        assert File.read!(release <> "/fixture") == "keep"
        for file <- protected, do: assert(File.read!(file) == "keep")

        if c.linked do
          assert git(c.s, ["branch", "--list", @branch]) == ""
        else
          admin = c.r <> "/cleanup-retired/administration"
          assert git(c.r, ["--git-dir=" <> admin, "branch", "--list", @branch]) == ""
        end

        assert git(c.r <> "/upstream", ["show-ref"]) == refs
        assert git(unrelated, ["rev-parse", "HEAD"]) == unrelated_head
      end
    end
  end

  for linked <- [false, true] do
    @tag linked: linked
    test "primary storage redirection holds linked=#{linked}", c do
      plan = sweep(c)
      repo = if unquote(linked), do: c.s, else: c.p
      File.write!(repo <> "/.git/commondir", "/missing\n")
      assert sweep(c, [plan.token]).reason == "redirected primary Git storage"
      assert File.dir?(c.p)
    end
  end

  test "squash history, preview, removal and replay", c do
    plan = sweep(c)
    assert plan.decision == :remove, plan.reason
    assert File.dir?(c.p)
    assert sweep(c, [plan.token]).decision == :removed
    refute File.exists?(c.p)
    refute File.exists?(c.r <> "/cleanup.clone")
    assert File.exists?(c.r <> "/commit.json")
    assert sweep(c, [plan.token]).decision == :hold
  end

  test "retired files and administrative data retain writes through open handles", c do
    plan = sweep(c)
    a = File.open!(c.p <> "/file", [:append])
    b = File.open!(c.p <> "/.git/info/exclude", [:append])
    assert sweep(c, [plan.token]).decision == :removed

    for f <- [a, b] do
      IO.write(f, "late")
      File.close(f)
    end

    for path <- ["files/file", "administration/info/exclude"] do
      assert String.ends_with?(File.read!(c.r <> "/cleanup-retired/" <> path), "late")
    end
  end

  @tag linked: true
  test "a second checkout of the same branch blocks retirement", c do
    git(c.s, ["worktree", "add", "--force", c.r <> "/duplicate", @branch])
    assert sweep(c).decision == :hold
    assert File.dir?(c.p)
  end

  @tag linked: true
  test "redirected parent of the local ref blocks retirement", c do
    refs = c.s <> "/.git/refs/heads/factory-eval"
    File.rename!(refs, c.r <> "/outside")
    File.ln_s!(c.r <> "/outside", refs)
    assert sweep(c).decision == :hold
    assert File.dir?(c.p)
  end

  @tag linked: true
  test "resume after moving files before retiring the registration", c do
    save(c.r <> "/cleanup.pending", %{
      inode: File.lstat!(c.s <> "/.git").inode,
      tip: c.evidence.approved_head,
      kind: "linked",
      work_inode: File.lstat!(c.p).inode,
      registration: File.lstat!(git(c.p, ["rev-parse", "--absolute-git-dir"])).inode
    })

    File.mkdir!(c.r <> "/cleanup-retired")
    File.rename!(c.p, c.r <> "/cleanup-retired/files")
    plan = sweep(c)
    assert plan.kind == :stale
    assert sweep(c, [plan.token]).decision == :removed
    assert git(c.s, ["branch", "--list", @branch]) == ""
  end

  for linked <- [false, true] do
    @tag repairs: true, linked: linked
    test "recurring cleanup verifies every repair before retirement linked=#{linked}", c do
      ops = {fn _ -> true end, &evidence/3}
      [first, middle, last] = c.evidence.commits

      for history <- [[first, last], [middle, last], [first, first, last], [first, last, middle]] do
        save(c.r <> "/merge.json", %{c.evidence | commits: history})
        assert [%{decision: :hold}] = FactoryCleanup.reconcile(c.root, ops)
        assert File.dir?(c.p)
      end

      save(c.r <> "/merge.json", c.evidence)
      save(c.r <> "/review-input.json", %{head: middle})
      assert [%{decision: :hold}] = FactoryCleanup.reconcile(c.root, ops)
      save(c.r <> "/review-input.json", %{head: last})
      assert [%{decision: :removed, tip: ^last}] = FactoryCleanup.reconcile(c.root, ops)
      refute File.exists?(c.p)
      assert JSON.decode!(File.read!(c.r <> "/commit.json"))["commit"] == first
    end
  end

  test "preview advances one dispatch per tick without applying", c do
    File.mkdir!(c.root <> "/dispatches/00000000-0000-0000-0000-000000000000")
    ops = {fn _ -> true end, &evidence/3}
    assert [%{decision: :hold}] = FactoryCleanup.preview_next(c.root, ops)
    assert [%{decision: :remove}] = FactoryCleanup.preview_next(c.root, ops)
    assert File.dir?(c.p)
  end

  test "service advances past a stalled dispatch", c do
    other = "00000000-0000-0000-0000-000000000000"
    File.mkdir!(c.root <> "/dispatches/" <> other)
    ops = {fn _ -> true end, &evidence/3}
    assert [%{decision: :hold}] = FactoryCleanup.reconcile(c.root, ops)
    assert [%{decision: :removed}] = FactoryCleanup.reconcile(c.root, ops)
  end

  test "automatic reconciliation rechecks evidence and holds a revoked approval", c do
    fresh = fn id, key, run ->
      current = evidence(id, key, run)
      save(run <> "/merge.json", %{c.evidence | approved_head: nil})
      current
    end

    assert [%{decision: :hold}] = FactoryCleanup.reconcile(c.root, {fn _ -> true end, fresh})
    assert File.dir?(c.p)
    save(c.r <> "/merge.json", c.evidence)

    assert [%{decision: :removed}] =
             FactoryCleanup.reconcile(c.root, {fn _ -> true end, &evidence/3})

    refute File.exists?(c.p)
  end

  test "approval, locks, ignored changes and changed tips", c do
    token = sweep(c).token
    save(c.r <> "/merge.json", %{c.evidence | approved_head: nil})
    assert sweep(c).decision == :hold
    save(c.r <> "/merge.json", c.evidence)

    for name <- ["/.git/local-handoff.json", "/.git/index.lock", "/untracked", "/ignored"] do
      File.write!(c.p <> "/.git/info/exclude", "ignored\n")
      File.write!(c.p <> name, "new")
      assert sweep(c, [token]).decision == :hold
      File.rm!(c.p <> name)
    end

    git(c.p, ["commit", "--allow-empty", "-m", "later"])
    assert sweep(c, [token]).decision == :hold
    assert File.dir?(c.p)
  end

  test "busy and blocked dispatches and unrelated releases", c do
    File.mkdir!(c.root <> "/releases")

    assert [%{decision: :hold}] =
             FactoryCleanup.sweep(c.root, [], {fn _ -> false end, &evidence/3})

    save(c.d <> "/outcome.json", %{status: "blocked"})
    assert sweep(c).decision == :hold
    assert File.dir?(c.root <> "/releases")
  end

  test "claims, queue lock, controller lock and dirty tracked work", c do
    for lock <- [
          c.root <> "/active",
          c.r <> "/work/.controller-lock",
          Path.dirname(c.root) <> "/claims/" <> @id
        ] do
      File.mkdir_p!(lock)
      assert sweep(c).decision == :hold
      File.rmdir!(lock)
    end

    File.write!(c.p <> "/file", "edited")
    assert sweep(c).decision == :hold
  end

  @tag linked: true
  test "a clean replacement cannot inherit the earlier preview or pending plan", c do
    plan = sweep(c)
    original = File.lstat!(c.p).inode
    reg = File.lstat!(git(c.p, ["rev-parse", "--absolute-git-dir"])).inode
    File.rename!(c.p, c.r <> "/original")
    File.cp_r!(c.r <> "/original", c.p)
    assert sweep(c, [plan.token]).decision == :remove
    assert sweep(c).token != plan.token

    save(c.r <> "/cleanup.pending", %{
      inode: File.lstat!(c.s <> "/.git").inode,
      tip: c.evidence.approved_head,
      kind: "linked",
      work_inode: original,
      registration: reg
    })

    assert sweep(c).decision == :hold
    assert File.dir?(c.p)
  end

  for step <- [:files, :admin, :deleted] do
    @tag step: step
    test "resume clone retirement after #{step}", c do
      save(c.r <> "/cleanup.pending", %{
        inode: File.lstat!(c.p <> "/.git").inode,
        tip: c.evidence.approved_head,
        kind: "clone",
        work_inode: File.lstat!(c.p).inode,
        config: Base.encode16(:crypto.hash(:sha256, File.read!(c.p <> "/.git/config")))
      })

      archive = c.r <> "/cleanup-retired"
      File.mkdir!(archive)
      File.rename!(c.p, archive <> "/files")
      admin = archive <> "/administration"
      if c.step != :files, do: File.rename!(archive <> "/files/.git", admin)

      if c.step == :deleted,
        do:
          save(c.r <> "/cleanup.ref-intent", %{
            inode: File.lstat!(admin).inode,
            tip: c.evidence.approved_head,
            ref: "refs/heads/" <> @branch
          })

      if c.step == :deleted,
        do:
          git(c.r, [
            "--git-dir=" <> admin,
            "update-ref",
            "-d",
            "refs/heads/" <> @branch,
            c.evidence.approved_head
          ])

      plan = sweep(c)
      assert plan.kind == :retired
      assert sweep(c, [plan.token]).decision == :removed
      assert git(c.r, ["--git-dir=" <> admin, "branch", "--list", @branch]) == ""
      assert File.read!(archive <> "/files/file") == "test"
    end
  end

  test "resume a verified quarantined clone", c do
    save(c.r <> "/cleanup.pending", %{
      inode: File.lstat!(c.p <> "/.git").inode,
      tip: c.evidence.approved_head,
      kind: "clone"
    })

    File.rename!(c.p, c.r <> "/cleanup.clone")
    assert sweep(c, [sweep(c).token]).decision == :removed
  end

  @tag linked: true
  test "external worktree removal cannot authorize branch deletion", c do
    save(c.r <> "/cleanup.pending", %{
      inode: File.lstat!(c.s <> "/.git").inode,
      tip: c.evidence.approved_head,
      kind: "linked"
    })

    git(c.s, ["worktree", "remove", c.p])
    plan = sweep(c)
    assert plan.decision == :hold
    assert git(c.s, ["rev-parse", @branch]) == c.evidence.approved_head
  end

  test "clone retirement refuses a recreated branch at the original tip", c do
    assert sweep(c, [sweep(c).token]).decision == :removed
    File.rm!(c.r <> "/cleanup.done")
    plan = sweep(c)
    assert plan.kind == :retired
    admin = "--git-dir=" <> c.r <> "/cleanup-retired/administration"
    git(c.r, [admin, "update-ref", "refs/heads/" <> @branch, c.evidence.approved_head])
    assert sweep(c, [plan.token]).decision == :hold
    assert git(c.r, [admin, "rev-parse", @branch]) == c.evidence.approved_head
  end

  test "reject a filter before invoking it", c do
    marker = c.r <> "/invoked"
    git(c.p, ["config", "filter.bad.clean", "touch '" <> marker <> "' && cat"])
    File.write!(c.p <> "/.git/info/attributes", "file filter=bad\n")
    File.write!(c.p <> "/file", "changed")
    assert sweep(c).reason == "unsupported Git configuration"
    refute File.exists?(marker)
  end

  @tag linked: true
  test "missing directory with staged bytes or revert state retains registration", c do
    reg = git(c.p, ["rev-parse", "--absolute-git-dir"])
    File.write!(c.p <> "/file", "staged")
    git(c.p, ["add", "file"])
    File.rm_rf!(c.p)
    File.write!(reg <> "/REVERT_HEAD", c.evidence.approved_head)
    assert sweep(c).reason == "checkpoint or incomplete Git operation"
    File.rm!(reg <> "/REVERT_HEAD")
    assert sweep(c).decision == :hold
    assert File.regular?(reg <> "/index")
  end

  test "raw file changes and interrupted cleanup cannot block unrelated dispatches", c do
    File.write!(c.p <> "/.git/info/attributes", "file text\n")
    File.write!(c.p <> "/file", "test\r\n")
    assert sweep(c).reason == "working bytes changed"
    File.write!(c.p <> "/file", "test")
    token = sweep(c).token
    parent = self()

    pid =
      spawn(fn ->
        FactoryCleanup.sweep(
          c.root,
          [token],
          {fn _ ->
             if File.dir?(Path.dirname(c.root) <> "/claims/" <> @id) do
               send(parent, :locked)
               Process.sleep(:infinity)
             end

             true
           end, &evidence/3}
        )
      end)

    assert_receive :locked, 5000
    Process.exit(pid, :kill)
    refute File.exists?(c.root <> "/active")
    assert sweep(c).decision == :hold
  end

  @tag linked: true
  test "stale hidden index entries hold", c do
    git(c.p, ["update-index", "--skip-worktree", "file"])
    File.rm_rf!(c.p)
    assert sweep(c).reason == "hidden registration flags"
  end

  test "preserve operator files and executable bit changes even with filemode off", c do
    File.write!(c.p <> "/.git/local-notes.txt", "keep me")
    assert sweep(c).reason == "unexpected administrative files"
    File.rm!(c.p <> "/.git/local-notes.txt")
    git(c.p, ["config", "core.filemode", "false"])
    File.chmod!(c.p <> "/file", 0o755)
    assert sweep(c).reason == "executable mode changed"
  end

  test "stop when fresh evidence sees a write during metadata archival", c do
    plan = sweep(c)

    idle = fn root ->
      if Path.wildcard(root <> "/cleanup-metadata-*") != [] do
        File.write!(root <> "/cleanup.clone/late", "keep")
      end

      true
    end

    assert [%{decision: :hold}] = FactoryCleanup.sweep(c.root, [plan.token], {idle, &evidence/3})
    assert File.read!(c.r <> "/cleanup.clone/late") == "keep"
  end

  for kind <- [:clone, :linked, :stale] do
    @tag linked: kind != :clone
    test "nested administrative write during archive holds #{kind}", c do
      reg =
        if unquote(kind) == :clone,
          do: c.r <> "/cleanup.clone/.git",
          else: git(c.p, ["rev-parse", "--absolute-git-dir"])

      if unquote(kind) == :stale, do: File.rm_rf!(c.p)
      plan = sweep(c)
      late = reg <> "/logs/late"

      idle = fn root ->
        if Path.wildcard(root <> "/cleanup-metadata-*") != [] do
          File.mkdir_p!(Path.dirname(late))
          File.write!(late, "keep")
        end

        true
      end

      assert [%{decision: :hold}] =
               FactoryCleanup.sweep(c.root, [plan.token], {idle, &evidence/3})

      assert File.read!(late) == "keep"
    end
  end

  test "queue admission during archive prevents removal", c do
    plan = sweep(c)

    idle = fn root ->
      if Path.wildcard(root <> "/cleanup-metadata-*") != [],
        do: File.mkdir_p!(c.root <> "/active")

      true
    end

    assert [%{decision: :hold}] = FactoryCleanup.sweep(c.root, [plan.token], {idle, &evidence/3})
    assert File.dir?(c.r <> "/cleanup.clone")
    assert File.dir?(c.root <> "/active")
  end

  for stale <- [true, false] do
    @tag linked: true
    test "foreign common directory holds before registration inspection stale=#{stale}", c do
      reg = git(c.p, ["rev-parse", "--absolute-git-dir"])
      if unquote(stale), do: File.rm_rf!(c.p)
      plan = sweep(c)
      target = c.r <> "/foreign"
      git(c.s, ["clone", "--quiet", "--no-local", c.s, target])
      File.write!(reg <> "/commondir", target <> "/.git\n")
      assert sweep(c).reason == "foreign common directory"
      assert sweep(c, [plan.token]).decision == :hold
      assert File.dir?(reg)
      assert File.dir?(target <> "/.git")
    end

    @tag linked: true
    test "protect registration state and unpublished objects stale=#{stale}", c do
      reg = git(c.p, ["rev-parse", "--absolute-git-dir"])
      git(c.p, ["commit", "--allow-empty", "-m", "unpublished"])
      git(c.p, ["reset", "--soft", "HEAD^"])
      if unquote(stale), do: File.rm_rf!(c.p)
      marker = reg <> "/local-handoff.json"
      File.write!(marker, "checkpoint")
      assert sweep(c).reason == "checkpoint or incomplete Git operation"
      File.rm!(marker)
      assert sweep(c).reason == "unreachable objects"
    end

    @tag linked: true
    test "recover after ref deletion without deleting a replacement stale=#{stale}", c do
      if unquote(stale), do: File.rm_rf!(c.p)
      assert sweep(c, [sweep(c).token]).decision == :removed
      done = c.r <> "/cleanup.done"
      File.rm!(done)
      plan = sweep(c)
      assert plan.kind == :completed
      git(c.s, ["branch", @branch, c.evidence.approved_head])
      assert sweep(c, [plan.token]).decision == :hold
      assert git(c.s, ["rev-parse", @branch]) == c.evidence.approved_head
      git(c.s, ["branch", "-D", @branch])
      File.mkdir!(c.p)
      assert sweep(c, [plan.token]).decision == :hold
      File.rmdir!(c.p)
      assert sweep(c, [plan.token]).decision == :removed
      assert File.read!(done) == c.evidence.approved_head
      assert git(c.s, ["branch", "--list", @branch]) == ""
    end

    @tag linked: true
    test "linked removal stale=#{stale}", c do
      if unquote(stale), do: File.rm_rf!(c.p)
      plan = sweep(c)
      assert plan.decision == :remove, plan.reason
      assert sweep(c, [plan.token]).decision == :removed
      refute File.exists?(c.p)
      assert git(c.s, ["branch", "--list", @branch]) == ""
      refute git(c.s, ["worktree", "list"]) =~ c.p
    end
  end
end
