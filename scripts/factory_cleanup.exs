defmodule FactoryCleanup do
  @repo "sondy91/software-factory"
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @sha ~r/\A[0-9a-f]{40}\z/

  defp reason(%MatchError{}), do: "dispatch, run or merge evidence mismatch"
  defp reason(e), do: Exception.message(e)
  defp check(ok, reason), do: unless(ok, do: raise(reason))
  defp absent(path), do: File.lstat(path) == {:error, :enoent}

  defp dir(path) do
    check(
      match?({:ok, %{type: :directory}}, File.lstat(path)),
      "missing or unsafe directory #{path}"
    )

    path
  end

  defp read(path) do
    check(match?({:ok, %{type: :regular}}, File.lstat(path)), "missing or unsafe #{path}")
    JSON.decode!(File.read!(path))
  end

  defp git(path, args) do
    env = for {key, _} <- System.get_env(), String.starts_with?(key, "GIT_"), do: {key, nil}

    {out, status} =
      System.cmd(
        "git",
        [
          "--no-replace-objects",
          "-C",
          path,
          "-c",
          "core.fsmonitor=false",
          "-c",
          "core.hooksPath=/dev/null" | args
        ],
        env:
          env ++
            [
              {"GIT_CONFIG_NOSYSTEM", "1"},
              {"GIT_CONFIG_GLOBAL", "/dev/null"},
              {"LINEAR_API_KEY", nil},
              {"GIT_OPTIONAL_LOCKS", "0"},
              {"GIT_ALLOW_PROTOCOL", ""}
            ],
        stderr_to_stdout: true
      )

    check(status == 0, "git #{hd(args)} failed")
    String.trim_trailing(out, "\n")
  end

  defp live_evidence(id, key, run) do
    base = read(Path.join(run, "run.json"))["base_sha"]

    case System.cmd(
           "node",
           [Path.join(__DIR__, "factory-preflight.mjs"), "--cleanup", id, key, run, base],
           stderr_to_stdout: true
         ) do
      {output, 0} -> JSON.decode!(output)
      _ -> raise "Cannot verify Linear Done, merged PR, checks and exact approval"
    end
  end

  def idle?(path) do
    System.cmd("lsof", ["-Fn", "+D", path], stderr_to_stdout: true) == {"", 1}
  end

  def sweep(root, approvals \\ [], ops \\ {&idle?/1, &live_evidence/3}) do
    selected(root, approvals, ops, :all)
  end

  defp selected(root, approvals, ops, only) do
    dispatches = dir(Path.join(dir(root), "dispatches"))

    for id <- File.ls!(dispatches), Regex.match?(@uuid, id), only == :all or id == only do
      dispatch = Path.join(dispatches, id)

      try do
        %{"issue_id" => ^id, "issue" => key, "run" => run} =
          read(Path.join(dir(dispatch), "intent.json"))

        check(
          Regex.match?(~r/\AAS-[0-9]+\z/, key) and Path.dirname(run) == Path.join(root, "runs") and
            Regex.match?(~r/\A#{key}-[a-f0-9]{16}\z/, Path.basename(run)),
          "invalid dispatch"
        )

        path = Path.join([run, "work", key])
        item = %{issue: key, path: path, branch: "factory-eval/#{id}", tip: nil}
        process(root, dispatch, run, id, item, approvals, ops)
      rescue
        e -> %{dispatch: dispatch, decision: :hold, reason: reason(e)}
      end
    end
  end

  # The supervisor can opt into the same preview and exact-token checks.
  def reconcile(root, ops \\ {&idle?/1, &live_evidence/3}) do
    if absent(root) or absent(Path.join(dir(root), "dispatches")) do
      []
    else
      next_dispatch(root, ops, :apply)
    end
  end

  def preview_next(root, ops \\ {&idle?/1, &live_evidence/3}) do
    if absent(root) or absent(Path.join(dir(root), "dispatches")),
      do: [],
      else: next_dispatch(root, ops, :preview)
  end

  defp next_dispatch(root, ops, mode) do
    ids =
      Path.join(dir(root), "dispatches")
      |> dir()
      |> File.ls!()
      |> Enum.filter(&Regex.match?(@uuid, &1))
      |> Enum.sort()

    cursor =
      Path.join(root, if(mode == :preview, do: "cleanup-preview.cursor", else: "cleanup.cursor"))

    previous = if absent(cursor), do: "", else: File.read!(cursor)

    case Enum.find(ids, List.first(ids), &(&1 > previous)) do
      nil ->
        []

      id ->
        # Advance before external calls so a slow dispatch cannot starve the rest.
        tmp = cursor <> "." <> Base.encode16(:crypto.strong_rand_bytes(12))
        File.write!(tmp, id, [:exclusive, :sync])
        File.rename!(tmp, cursor)

        case selected(root, [], ops, id) do
          [%{decision: :remove, token: token}] when mode == :apply ->
            selected(root, [token], ops, id)

          rows ->
            rows
        end
    end
  end

  # commit.json is immutable. Repairs advance the reviewed head, never the original receipt.
  defp candidate(run) do
    first = read(Path.join(run, "commit.json"))["commit"]
    input = Path.join(run, "review-input.json")
    tip = if absent(input), do: first, else: read(input)["head"]
    {first, tip}
  end

  defp process(root, d, r, id, item, approvals, ops) do
    dir(Path.dirname(r))
    dir(r)
    {_, tip} = candidate(r)
    item = %{item | tip: tip}
    inspect_item(root, d, r, id, item, approvals, ops)
  rescue
    e -> Map.merge(item, %{decision: :hold, reason: reason(e)})
  end

  defp inspect_item(root, d, r, id, item, approvals, ops) do
    verify = fn -> verify!(root, d, r, id, item, ops, nil) end
    check(absent(Path.join(root, "active")), "active queue")
    plan = verify.()

    token =
      :crypto.hash(:sha256, :erlang.term_to_binary({item, plan})) |> Base.encode16(case: :lower)

    preview =
      Map.merge(item, %{
        decision: :remove,
        reason: "approved merge and Done verified",
        token: token,
        kind: elem(plan, 0)
      })

    if token in approvals do
      lock = Path.join([Path.dirname(root), "claims", id])
      File.mkdir_p!(Path.dirname(lock))
      File.mkdir!(lock)
      owner = File.lstat!(lock).inode
      verify = fn -> verify!(root, d, r, id, item, ops, owner) end

      try do
        audit(r, preview)
        check(verify.() == plan, "plan changed")
        remove!(plan, item, r, verify, root)
        audit(r, %{preview | decision: :removed})
      after
        if File.lstat!(lock).inode == owner, do: File.rmdir!(lock)
      end
    else
      preview
    end
  rescue
    e ->
      result = Map.merge(item, %{decision: :hold, reason: reason(e)})

      if approvals != [] and absent(Path.join(r, "cleanup.done")),
        do: audit(r, result),
        else: result
  end

  defp audit(r, result) do
    file = Path.join(r, "cleanup.jsonl")
    check(absent(file) or File.lstat!(file).type == :regular, "unsafe journal")

    File.write!(file, [JSON.encode!(Map.put(result, :at, DateTime.utc_now())), "\n"], [
      :append,
      :sync
    ])

    result
  end

  defp verify!(root, d, r, id, %{issue: key, path: p, tip: tip, branch: b}, {idle, lookup}, owner) do
    check(absent(Path.join(root, "active")), "active queue")
    %{"issue_id" => ^id, "issue" => ^key, "run" => ^r} = read(Path.join(dir(d), "intent.json"))
    dir(r)
    work = dir(Path.dirname(p))
    check(absent(Path.join(work, ".controller-lock")), "controller lock")
    scratch = Path.join(r, "scratch")
    claim = Path.join([Path.dirname(root), "claims", id])

    owned =
      if owner,
        do: File.lstat!(dir(claim)).inode == owner and File.ls!(claim) == [],
        else: absent(claim)

    check(owned and absent(Path.join(r, "cleanup.done")), "claimed or already completed")
    %{"status" => "ready_for_review"} = read(Path.join(d, "outcome.json"))

    %{
      "issue_id" => ^id,
      "issue_key" => ^key,
      "repo" => @repo,
      "base" => "main",
      "base_sha" => base,
      "workspace" => ^p,
      "work" => ^work,
      "scratch" => ^scratch
    } = read(Path.join(r, "run.json"))

    {first, ^tip} = candidate(r)
    evidence = lookup.(id, key, r)

    %{
      "project" => "eb5a33c5-cf4e-4c51-8c61-fe60d117b537",
      "issue_id" => ^id,
      "issue" => ^key,
      "owner" => "5d1cde63-c19f-4de7-b168-031ea547bee4",
      "state" => "Done",
      "blocked" => false,
      "repo" => @repo,
      "base" => "main",
      "branch" => ^b,
      "pr" => pr,
      "linked_pr" => pr,
      "checks" => "PASS",
      "evidence" => true,
      "approved_head" => ^tip,
      "commits" => [^first | _] = commits,
      "merged" => true,
      "merge_sha" => merge,
      "on_main" => true
    } = evidence

    check(
      is_integer(pr) and pr > 0 and Enum.all?([base, tip, merge], &Regex.match?(@sha, &1)),
      "invalid merge identity"
    )

    check(
      List.last(commits) == tip and Enum.all?(commits, &Regex.match?(@sha, &1)),
      "unrecognized repair history"
    )

    check(idle.(r), "active process or process inspection failed")
    staged = Path.join(r, "cleanup.clone")
    check(absent(staged) or absent(p), "workspace recreated")
    path = if absent(staged), do: p, else: staged
    ref = "refs/heads/" <> b

    pending = Path.join(r, "cleanup.pending")
    record = if absent(pending), do: %{}, else: read(pending)

    if absent(path) and record["kind"] == "clone" do
      retired_clone!(r, record, tip, ref, evidence)
    else
      verify_checkout!(path, staged, scratch, r, p, ref, tip, base, id, key, evidence)
    end
  end

  defp retired_clone!(r, record, tip, ref, evidence) do
    archive = dir(Path.join(r, "cleanup-retired"))
    files = dir(Path.join(archive, "files"))
    nested = Path.join(files, ".git")
    admin = Path.join(archive, "administration")
    check(absent(admin) != absent(nested), "ambiguous retired metadata")
    meta = dir(if absent(admin), do: nested, else: admin)

    check(
      record["tip"] == tip and record["work_inode"] == File.lstat!(files).inode and
        record["inode"] == File.lstat!(meta).inode,
      "retired clone identity changed"
    )

    check(
      absent(Path.join(meta, "commondir")) and absent(Path.join(meta, "worktrees")) and
        absent(Path.join(meta, "config.worktree")) and
        File.lstat!(Path.join(meta, "config")).type == :regular and
        record["config"] == config_digest(meta),
      "retired configuration changed"
    )

    verify_ref_storage!(meta, ref)
    check(Path.wildcard(meta <> "/**/*.lock", match_dot: true) == [], "Git lock")

    refs =
      git(r, ["--git-dir=" <> meta, "for-each-ref", "--format=%(objectname) %(refname)", ref])

    intent = Path.join(r, "cleanup.ref-intent")

    if absent(intent) do
      check(refs == tip <> " " <> ref, "retired branch changed")
    else
      %{"ref" => ^ref, "tip" => ^tip, "inode" => inode} = read(intent)

      check(
        inode == record["inode"] and absent(nested) and absent(Path.join(meta, ref)) and
          refs == "",
        "uncertain deletion or replacement branch"
      )
    end

    {:retired, files, meta, record, evidence}
  end

  defp config_digest(meta),
    do: :crypto.hash(:sha256, File.read!(Path.join(meta, "config"))) |> Base.encode16()

  # Compare every parent, not just the endpoints. Squash merges need not contain the tip.
  defp linear_history?(repo, base, commits) do
    expected = Enum.zip_with(commits, [base | commits], fn sha, parent -> "#{sha} #{parent}" end)

    git(repo, ["rev-list", "--reverse", "--parents", base <> ".." <> List.last(commits)]) ==
      Enum.join(expected, "\n")
  end

  defp verify_checkout!(path, staged, scratch, r, p, ref, tip, base, id, key, evidence) do
    kind =
      cond do
        absent(path) -> :stale
        File.lstat!(dir(path) <> "/.git").type == :regular -> :linked
        true -> :clone
      end

    repo = if kind == :clone, do: path, else: dir(scratch)
    meta = dir(Path.join(repo, ".git"))
    check(absent(Path.join(meta, "commondir")), "redirected primary Git storage")
    verify_ref_storage!(meta, ref)
    config = Path.join(meta, "config")

    check(
      File.lstat!(config).type == :regular and absent(Path.join(meta, "config.worktree")),
      "unsafe Git configuration"
    )

    keys =
      git(repo, ["config", "--no-includes", "--file", config, "--name-only", "--list"])
      |> String.split("\n")

    check(
      Enum.all?(
        keys,
        &Regex.match?(
          ~r/\A(core\.(repositoryformatversion|filemode|bare|logallrefupdates|ignorecase|precomposeunicode)|factory\.(issue|repository|commit|base)|remote\.origin\.(url|fetch)|branch\.main\.(remote|merge)|user\.(name|email))\z/,
          &1
        )
      ),
      "unsupported Git configuration"
    )

    pending = Path.join(r, "cleanup.pending")

    inode = File.lstat!(meta).inode
    registrations = Path.join(meta, "worktrees")

    unless absent(registrations) do
      for entry <- File.ls!(dir(registrations)) do
        folder = dir(Path.join(registrations, entry))

        for name <- ~w(gitdir commondir HEAD) do
          check(
            File.lstat!(Path.join(folder, name)).type == :regular,
            "invalid registration pointer"
          )
        end

        check(
          File.read!(Path.join(folder, "commondir")) == "../..\n" and
            Path.expand("../..", folder) == meta,
          "foreign common directory"
        )

        check(absent(Path.join(folder, "config.worktree")), "registration configuration")
      end
    end

    trees = git(repo, ["worktree", "list", "--porcelain"]) |> String.split("\n\n")

    holders = Enum.filter(trees, fn tree -> ("branch " <> ref) in String.split(tree, "\n") end)
    check(length(holders) <= 1, "branch has multiple worktrees")

    kind =
      if path == staged or not absent(pending) do
        %{"inode" => ^inode, "tip" => ^tip, "kind" => original} = read(pending)

        cond do
          kind == :stale and original in ["linked", "stale"] and
              Enum.all?(trees, fn t ->
                not String.contains?(t, ["worktree " <> p, "branch " <> ref])
              end) ->
            :branch

          kind == :stale and original == "linked" ->
            retired = dir(Path.join(r, "cleanup-retired"))
            files = dir(Path.join(retired, "files"))

            check(
              read(pending)["work_inode"] == File.lstat!(files).inode and
                File.ls!(retired) == ["files"],
              "unverified retired worktree"
            )

            :stale

          original == Atom.to_string(kind) ->
            kind

          true ->
            raise "interrupted cleanup changed"
        end
      else
        kind
      end

    registration =
      if kind in [:linked, :stale] do
        regs = dir(Path.join(meta, "worktrees"))

        [reg] =
          for entry <- File.ls!(regs),
              folder = dir(Path.join(regs, entry)),
              File.read!(Path.join(folder, "gitdir")) == p <> "/.git\n",
              do: folder

        if kind == :linked,
          do: check(File.read!(p <> "/.git") == "gitdir: " <> reg <> "\n", "foreign Git pointer")

        check(absent(Path.join(reg, "locked")), "locked registration")
        [reg]
      else
        []
      end

    work_inode = if kind in [:linked, :clone], do: File.lstat!(path).inode
    reg_inode = if registration != [], do: File.lstat!(hd(registration)).inode

    if not absent(pending) do
      record = read(pending)

      if kind == :linked or (kind == :clone and Map.has_key?(record, "work_inode")),
        do: check(record["work_inode"] == work_inode, "replacement worktree")

      if registration != [],
        do: check(record["registration"] == reg_inode, "replacement registration")
    end

    for location <- [meta | registration],
        file <-
          ~w(local-handoff.json local-session.json MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD REBASE_HEAD BISECT_LOG BISECT_START MERGE_MSG AUTO_MERGE rebase-apply rebase-merge sequencer) do
      check(absent(Path.join(location, file)), "checkpoint or incomplete Git operation")
    end

    for reg <- registration do
      check(File.lstat!(Path.join(reg, "index")).type == :regular, "missing registration index")

      check(
        not Regex.match?(~r/^[a-zS] /m, git(repo, ["--git-dir=" <> reg, "ls-files", "-v"])),
        "hidden registration flags"
      )

      git(repo, ["--git-dir=" <> reg, "diff-index", "--cached", "--quiet", tip, "--"])
    end

    for admin <- if(kind == :clone, do: [meta], else: registration) do
      allowed =
        ~w(HEAD refs logs objects hooks config description index info packed-refs COMMIT_EDITMSG ORIG_HEAD FETCH_HEAD commondir gitdir)

      check(File.ls!(admin) -- allowed == [], "unexpected administrative files")
    end

    check(Path.wildcard(meta <> "/**/*.lock", match_dot: true) == [], "Git lock")

    ref_intent = Path.join(r, "cleanup.ref-intent")
    if kind == :branch, do: verify_retired_registration!(r, p, pending)
    finalized = kind == :branch and not absent(ref_intent)

    if finalized do
      # A conditional deletion may have succeeded before cleanup.done was durable.
      # Never delete again after this boundary, even for a recreated identical tip.
      %{"ref" => ^ref, "tip" => ^tip, "inode" => ^inode} = read(ref_intent)

      check(
        absent(Path.join(meta, ref)) and
          git(repo, ["for-each-ref", "--format=%(refname)", ref]) == "",
        "uncertain deletion or replacement branch"
      )
    else
      check(absent(ref_intent), "replacement worktree after branch retirement")

      check(
        git(repo, ["rev-parse", "--verify", ref]) == tip and
          linear_history?(repo, base, evidence["commits"]),
        "changed or unpublished tip"
      )

      check(git(repo, ["fsck", "--no-reflogs", "--unreachable"]) == "", "unreachable objects")
    end

    if kind == :clone do
      check(
        trees == ["worktree #{path}\nHEAD #{tip}\nbranch #{ref}"] and
          git(repo, ["for-each-ref", "--format=%(refname) %(objectname)"]) in [
            ref <> " " <> tip,
            ref <> " " <> tip <> "\nrefs/heads/main " <> base
          ] and
          git(repo, ["remote"]) == "",
        "unexpected refs or worktrees"
      )

      check(
        absent(meta <> "/worktrees") and absent(meta <> "/modules") and
          absent(meta <> "/objects/info/alternates"),
        "shared Git storage"
      )
    else
      check(
        path == p and git(repo, ["config", "--local", "factory.issue"]) == id and
          git(repo, ["config", "--local", "factory.repository"]) == @repo,
        "foreign scratch"
      )

      expected = "worktree #{p}\nHEAD #{tip}\nbranch #{ref}"

      check(
        kind == :branch or
          Enum.any?(trees, fn tree ->
            if kind == :linked,
              do: tree == expected,
              else: String.starts_with?(tree, expected <> "\nprunable ")
          end),
        "unverified registration"
      )
    end

    if kind in [:clone, :linked] do
      check(
        git(path, ["symbolic-ref", "HEAD"]) == ref and
          git(path, ["rev-parse", "--path-format=absolute", "--git-common-dir"]) == meta,
        "foreign checkout"
      )

      check(
        not Regex.match?(~r/^[a-zS] /m, git(path, ["ls-files", "-v"])),
        "hidden index changes"
      )

      # Compare raw bytes. Git status can normalize line endings through attributes.
      for entry <- String.split(git(path, ["ls-tree", "-rz", tip]), <<0>>, trim: true) do
        [info, name] = String.split(entry, "\t", parts: 2)
        [mode, "blob", oid] = String.split(info)
        file = Path.join(path, name)

        bytes =
          case {mode, File.lstat!(file).type} do
            {"120000", :symlink} ->
              File.read_link!(file)

            {m, :regular} when m in ["100644", "100755"] ->
              executable = Bitwise.band(File.lstat!(file).mode, 0o100) != 0
              check(executable == (m == "100755"), "executable mode changed")
              File.read!(file)
          end

        raw =
          :crypto.hash(:sha, ["blob ", Integer.to_string(byte_size(bytes)), <<0>>, bytes])
          |> Base.encode16(case: :lower)

        check(raw == oid, "working bytes changed")
      end

      status =
        git(path, [
          "status",
          "--porcelain",
          "--ignored",
          "--untracked-files=all",
          "--ignore-submodules=none"
        ])

      for line <- String.split(status, "\n", trim: true) do
        check(
          preserved?(line, path, r, key),
          "dirty, untracked or unexpected ignored files"
        )
      end
    end

    {if(finalized, do: :completed, else: kind), path, repo, {inode, work_inode, reg_inode},
     evidence}
  end

  defp verify_retired_registration!(r, p, pending) do
    archived = dir(Path.join(r, "cleanup-retired"))
    retired = dir(Path.join(archived, "registration"))
    pending_record = read(pending)

    check(
      File.lstat!(retired).inode == pending_record["registration"] and
        File.read!(Path.join(retired, "gitdir")) == p <> "/.git\n",
      "retired registration changed"
    )

    files = Path.join(archived, "files")

    if pending_record["kind"] == "linked" do
      check(
        File.lstat!(dir(files)).inode == pending_record["work_inode"],
        "retired workspace changed"
      )
    else
      check(absent(files), "unexpected retired files")
    end
  end

  defp preserved?("!! .factory-worker-report.json", path, r, key) do
    report = read(r <> "/report.json")
    report["issue"] == key and report == read(path <> "/.factory-worker-report.json")
  end

  defp preserved?("!! .factory-worker-proposals.json", path, r, key) do
    saved = read(r <> "/operator-review.json")

    saved["issue"] == key and
      read(path <> "/.factory-worker-proposals.json") == %{
        "issue" => key,
        "proposals" => saved["proposals"]
      }
  end

  defp preserved?(_, _, _, _), do: false

  defp archive_admin!(r, folder) do
    target = Path.join(r, "cleanup-metadata-" <> Base.encode16(:crypto.strong_rand_bytes(12)))
    File.mkdir!(target)
    File.chmod!(target, 0o700)
    copy = Path.join(target, "metadata")
    File.cp_r!(folder, copy)
    fn -> compare!(folder, copy) end
  end

  defp compare!(source, copy) do
    %{type: type, mode: mode} = File.lstat!(source)
    %{type: ^type, mode: ^mode} = File.lstat!(copy)

    case type do
      :directory ->
        names = Enum.sort(File.ls!(source))
        check(names == Enum.sort(File.ls!(copy)), "metadata entries changed")
        Enum.each(names, &compare!(Path.join(source, &1), Path.join(copy, &1)))

      :regular ->
        check(File.read!(source) == File.read!(copy), "metadata bytes changed")

      :symlink ->
        check(File.read_link!(source) == File.read_link!(copy), "metadata link changed")
    end
  end

  # The queue checks this issue's existing claim after acquiring admission.
  # Never acquire the global dispatch lock in a cancellable cleanup process.
  defp exclusive!(root, action) do
    check(absent(Path.join(root, "active")), "active queue")
    action.()
  end

  defp verify_ref_storage!(meta, ref) do
    for parent <-
          ~w(refs refs/heads refs/heads/factory-eval logs logs/refs logs/refs/heads logs/refs/heads/factory-eval) do
      path = Path.join(meta, parent)
      unless absent(path), do: dir(path)
    end

    for name <- [ref, "logs/" <> ref, "packed-refs"] do
      path = Path.join(meta, name)
      check(absent(path) or File.lstat!(path).type == :regular, "redirected ref storage")
    end
  end

  defp retire!(r, work, registration) do
    archive = Path.join(r, "cleanup-retired")
    if absent(archive), do: File.mkdir!(archive)
    existing = File.ls!(dir(archive))

    check(
      existing == [] or
        (is_nil(work) and existing == ["files"] and
           read(Path.join(r, "cleanup.pending"))["work_inode"] ==
             File.lstat!(dir(Path.join(archive, "files"))).inode),
      "unexpected retirement archive"
    )

    File.chmod!(archive, 0o700)
    # Rename the original inodes so even an open writer's final bytes are retained.
    if work, do: File.rename!(work, Path.join(archive, "files"))

    if registration do
      File.rename!(registration, Path.join(archive, "registration"))
    else
      File.rename!(Path.join(archive, "files/.git"), Path.join(archive, "administration"))
    end
  end

  defp delete_clone_ref!(r, admin, ref, tip) do
    File.write!(
      Path.join(r, "cleanup.ref-intent"),
      JSON.encode!(%{ref: ref, tip: tip, inode: File.lstat!(admin).inode}),
      [:exclusive, :sync]
    )

    git(r, ["--git-dir=" <> admin, "update-ref", "--no-deref", "-d", ref, tip])
  end

  defp remove!({:completed, _, _, _, _} = plan, item, r, verify, root) do
    check(verify.() == plan, "retirement evidence changed")

    exclusive!(root, fn ->
      File.write!(Path.join(r, "cleanup.done"), item.tip, [:exclusive, :sync])
    end)
  end

  defp remove!({:retired, files, meta, record, _} = plan, item, r, verify, root) do
    check(verify.() == plan, "retired plan changed")

    exclusive!(root, fn ->
      admin = Path.join(Path.dirname(files), "administration")

      if meta != admin do
        check(absent(admin), "archive changed")
        File.rename!(meta, admin)
      end

      ref = "refs/heads/" <> item.branch
      check(File.lstat!(dir(admin)).inode == record["inode"], "retired repository changed")
      verify_ref_storage!(admin, ref)

      if absent(Path.join(r, "cleanup.ref-intent")) do
        delete_clone_ref!(r, admin, ref, item.tip)
      else
        check(
          absent(Path.join(admin, ref)) and
            git(r, ["--git-dir=" <> admin, "for-each-ref", "--format=%(refname)", ref]) == "",
          "replacement branch"
        )
      end

      File.write!(Path.join(r, "cleanup.done"), item.tip, [:exclusive])
    end)
  end

  defp remove!(
         {kind, path, repo, {inode, work_inode, reg_inode} = identity, evidence},
         item,
         r,
         verify,
         root
       ) do
    pending = Path.join(r, "cleanup.pending")

    if absent(pending),
      do:
        File.write!(
          pending,
          JSON.encode!(%{
            inode: inode,
            tip: item.tip,
            kind: kind,
            work_inode: work_inode,
            registration: reg_inode,
            config: if(kind == :clone, do: config_digest(Path.join(repo, ".git")))
          }),
          [
            :exclusive,
            :sync
          ]
        )

    if kind == :clone do
      staged = Path.join(r, "cleanup.clone")
      if path != staged, do: exclusive!(root, fn -> File.rename!(path, staged) end)
      check(verify.() == {:clone, staged, staged, identity, evidence}, "quarantine changed")
      # Preserve all administrative data, including nested operator files outside the index.
      compare = archive_admin!(r, Path.join(staged, ".git"))
      check(verify.() == {:clone, staged, staged, identity, evidence}, "changed during archive")

      exclusive!(root, fn ->
        compare.()
        retire!(r, staged, nil)
        admin = dir(Path.join([r, "cleanup-retired", "administration"]))
        check(File.lstat!(admin).inode == inode, "retired repository changed")
        ref = "refs/heads/" <> item.branch
        verify_ref_storage!(admin, ref)
        delete_clone_ref!(r, admin, ref, item.tip)
      end)
    else
      if kind != :branch do
        [reg] =
          for folder <- Path.wildcard(Path.join(repo, ".git/worktrees/*")),
              File.read!(Path.join(folder, "gitdir")) == path <> "/.git\n",
              do: folder

        compare = archive_admin!(r, reg)
        check(verify.() == {kind, path, repo, identity, evidence}, "changed during archive")

        exclusive!(root, fn ->
          compare.()

          check(
            File.lstat!(dir(reg)).inode == reg_inode and
              (kind != :linked or File.lstat!(dir(path)).inode == work_inode),
            "replacement during archive"
          )

          retire!(r, if(kind == :linked, do: path), reg)
        end)
      end

      check(
        verify.() == {:branch, path, repo, {inode, nil, nil}, evidence},
        "branch no longer safe"
      )

      exclusive!(root, fn ->
        verify_ref_storage!(dir(Path.join(repo, ".git")), "refs/heads/" <> item.branch)

        File.write!(
          Path.join(r, "cleanup.ref-intent"),
          JSON.encode!(%{ref: "refs/heads/" <> item.branch, tip: item.tip, inode: inode}),
          [:exclusive, :sync]
        )

        git(repo, ["update-ref", "--no-deref", "-d", "refs/heads/" <> item.branch, item.tip])
      end)
    end

    File.write!(Path.join(r, "cleanup.done"), item.tip, [:exclusive])
  end
end

unless System.get_env("FACTORY_CLEANUP_TEST") == "1" do
  root = Path.join(System.user_home!(), "Library/Application Support/SoftwareFactory/queue")

  approvals =
    case System.argv() do
      [] -> []
      ["--apply", token] -> [token]
      ["--reconcile"] -> :reconcile
      ["--preview-next"] -> :preview
    end

  rows =
    case approvals do
      :reconcile -> FactoryCleanup.reconcile(root)
      :preview -> FactoryCleanup.preview_next(root)
      tokens -> FactoryCleanup.sweep(root, tokens)
    end

  for row <- rows, do: IO.puts(JSON.encode!(row))

  if is_list(approvals) and approvals != [] and not Enum.any?(rows, &(&1.decision == :removed)),
    do: System.halt(1)
end
