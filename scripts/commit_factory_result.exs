defmodule FactoryCommit do
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @sha ~r/\A[0-9a-f]{40}\z/
  @digest ~r/\A[0-9a-f]{64}\z/
  @message ~r/\A(feat|fix|chore|docs|style|refactor|perf|test): [^\n]+\z/

  def preview!(workspace, issue, base, mirror \\ nil) do
    unless is_binary(workspace) and valid?(@uuid, issue) and valid?(@sha, base),
      do: raise("Provide a workspace, issue UUID and full base SHA")

    unless is_nil(mirror) or (is_binary(mirror) and Path.type(mirror) == :absolute),
      do: raise("Mirror path must be absolute")

    verify_identity!(workspace, issue, base)
    verify_clean_index!(workspace)

    if mirror,
      do: elem(mirror_preview_head!(workspace, issue, base, mirror), 0),
      else: snapshot!(workspace)
  end

  def commit!(workspace, issue, base, digest, message, mirror \\ nil) do
    unless valid?(@digest, digest) and valid?(@message, message),
      do: raise("Provide a reviewed SHA-256 and conventional commit message")

    verify_digest!(preview!(workspace, issue, base, mirror), digest)
    run!("npm", ["run", "qa"], cd: workspace, into: IO.stream(:stdio, :line))
    verify_digest!(preview!(workspace, issue, base, mirror), digest)

    if mirror do
      {diff, head} = mirror_preview_head!(workspace, issue, base, mirror)
      verify_digest!(diff, digest)
      # Fetch the branch ref, not a raw SHA: fetching an arbitrary SHA
      # needs uploadpack.allowAnySHA1InWant on the mirror. The FETCH_HEAD
      # check below rejects any mirror advance between preview and fetch.
      git!(workspace, ["fetch", "--no-tags", mirror, "factory-eval/#{issue}"])

      unless String.trim(git!(workspace, ["rev-parse", "FETCH_HEAD"])) == head,
        do: raise("Mirror head changed during adoption; re-run the review")

      git!(workspace, ["reset", "--hard", "FETCH_HEAD"])

      unless String.trim(git!(workspace, ["rev-parse", "HEAD"])) == head,
        do: raise("Mirror head changed during adoption; re-run the review")

      head
    else
      git!(workspace, ["add", "-A", "--", "."])
      # If anything changes between verification and staging, retain the index for inspection.
      staged =
        git!(workspace, [
          "diff",
          "--cached",
          "--binary",
          "--no-ext-diff",
          "--no-textconv",
          "--no-renames",
          "HEAD",
          "--"
        ])

      verify_digest!(staged, digest)
      git!(workspace, ["commit", "-m", message])
      String.trim(git!(workspace, ["rev-parse", "HEAD"]))
    end
  end

  # Worker commits atomically into a controller-provisioned mirror clone
  # (the workspace .git is protected by the sandbox). The reviewed object
  # is the total diff base..mirror-HEAD; the workspace tree must match it.
  defp mirror_preview_head!(workspace, issue, base, mirror) do
    unless File.dir?(Path.join(mirror, ".git")),
      do: raise("Worker mirror is missing; reconcile the run")

    unless String.trim(git!(mirror, ["branch", "--show-current"])) ==
             "factory-eval/#{issue}",
           do: raise("Mirror branch does not match")

    head = String.trim(git!(mirror, ["rev-parse", "HEAD"]))

    if head == base do
      raise("Mirror has no worker commits; commit checkpoints in the mirror")
    end

    try do
      git!(mirror, ["merge-base", "--is-ancestor", base, "HEAD"])
    rescue
      RuntimeError -> raise("Mirror base does not match the recorded base")
    end

    subjects =
      String.split(String.trim(git!(mirror, ["log", "--format=%s", "#{base}..HEAD"])), "\n")

    unless Enum.all?(subjects, &Regex.match?(@message, &1)),
      do: raise("Every mirror commit needs a semantic conventional message")

    parents =
      String.split(String.trim(git!(mirror, ["log", "--format=%P", "#{base}..HEAD"])), "\n")

    unless Enum.all?(parents, &(String.split(&1, " ") |> length() == 1)),
      do: raise("Merge commits are not allowed in a worker run")

    workspace_diff = snapshot!(workspace)

    mirror_diff =
      git!(mirror, [
        "diff",
        "--binary",
        "--no-ext-diff",
        "--no-textconv",
        "--no-renames",
        base,
        "HEAD",
        "--"
      ])

    unless digest(workspace_diff) == digest(mirror_diff),
      do: raise("Workspace tree differs from mirror HEAD; sync the mirror before handoff")

    {mirror_diff, head}
  end

  # Container workers commit directly on the issue branch. The reviewed
  # object is the total diff base..HEAD; the tree must be clean except
  # untracked .factory-* handoff files.
  def preview_container!(workspace, issue, base) do
    ensure_container_quarantine_safe!()

    unless is_binary(workspace) and valid?(@uuid, issue) and valid?(@sha, base),
      do: raise("Provide a workspace, issue UUID and full base SHA")

    unless String.trim(git!(workspace, ["branch", "--show-current"])) ==
             "factory-eval/#{issue}",
           do: raise("Worker branch does not match")

    head = String.trim(git!(workspace, ["rev-parse", "HEAD"]))

    if head == base do
      raise("Worker branch has no commits past the recorded base")
    end

    try do
      git!(workspace, ["merge-base", "--is-ancestor", base, "HEAD"])
    rescue
      RuntimeError -> raise("Worker branch or base does not match")
    end

    subjects =
      String.split(String.trim(git!(workspace, ["log", "--format=%s", "#{base}..HEAD"])), "\n")

    unless Enum.all?(subjects, &Regex.match?(@message, &1)),
      do: raise("Every worker commit needs a semantic conventional message")

    parents =
      String.split(String.trim(git!(workspace, ["log", "--format=%P", "#{base}..HEAD"])), "\n")

    unless Enum.all?(parents, &(String.split(&1, " ") |> length() == 1)),
      do: raise("Merge commits are not allowed in a worker run")

    status = git!(workspace, ["status", "--porcelain", "-z"])

    unless Enum.all?(
             String.split(status, <<0>>, trim: true),
             &String.starts_with?(&1, "?? .factory-")
           ),
           do: raise("Worker must leave the tree clean except untracked .factory-* handoff files")

    git!(workspace, [
      "diff",
      "--binary",
      "--no-ext-diff",
      "--no-textconv",
      "--no-renames",
      base,
      "HEAD",
      "--"
    ])
  end

  defp ensure_container_quarantine_safe! do
    raise "Container adoption disabled: worker Git metadata and tests require quarantine"
  end

  def commit_container!(workspace, issue, base, digest) do
    unless valid?(@digest, digest), do: raise("Provide a reviewed SHA-256")
    verify_digest!(preview_container!(workspace, issue, base), digest)
    run!("npm", ["run", "qa"], cd: workspace, into: IO.stream(:stdio, :line))
    verify_digest!(preview_container!(workspace, issue, base), digest)
    String.trim(git!(workspace, ["rev-parse", "HEAD"]))
  end

  def digest(diff), do: :crypto.hash(:sha256, diff) |> Base.encode16(case: :lower)

  defp verify_digest!(diff, digest) do
    unless diff != "" and digest(diff) == digest,
      do: raise("Working snapshot differs from the reviewed hash")
  end

  defp verify_identity!(workspace, issue, base) do
    unless String.trim(git!(workspace, ["branch", "--show-current"])) == "factory-eval/#{issue}" and
             String.trim(git!(workspace, ["rev-parse", "HEAD"])) == base,
           do: raise("Worker branch or base does not match")
  end

  defp verify_clean_index!(workspace) do
    if git!(workspace, ["diff", "--cached", "--name-only", "-z"]) != "",
      do: raise("Index must be clean")
  end

  defp snapshot!(workspace) do
    temp =
      Path.join(
        System.tmp_dir!(),
        "factory-index-" <> Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
      )

    File.mkdir!(temp)
    File.chmod!(temp, 0o700)
    index = Path.join(temp, "index")

    try do
      git!(workspace, ["read-tree", "HEAD"], index)
      git!(workspace, ["add", "-A", "--", "."], index)

      raw =
        git!(workspace, ["diff", "--cached", "--raw", "--no-renames", "-z", "HEAD", "--"], index)

      entries = String.split(raw, <<0>>, trim: true) |> Enum.take_every(2)

      if Enum.any?(
           entries,
           &Regex.match?(~r/\A:(?:(?:120000|160000) [0-7]{6}|[0-7]{6} (?:120000|160000)) /, &1)
         ),
         do: raise("Changed symlinks and submodules require manual review")

      git!(workspace, ["diff", "--cached", "--check", "HEAD", "--"], index)

      git!(
        workspace,
        [
          "diff",
          "--cached",
          "--binary",
          "--no-ext-diff",
          "--no-textconv",
          "--no-renames",
          "HEAD",
          "--"
        ],
        index
      )
    after
      File.rm(index)
      File.rmdir(temp)
    end
  end

  defp valid?(regex, value) when is_binary(value), do: Regex.match?(regex, value)
  defp valid?(_, _), do: false

  defp git!(workspace, args, index \\ nil) do
    removed =
      System.get_env()
      |> Enum.filter(fn {k, _} -> String.starts_with?(k, "GIT_") end)
      |> Enum.map(fn {k, _} -> {k, nil} end)

    safety =
      Enum.filter(
        [
          {"GIT_ALLOW_PROTOCOL", "file"},
          {"GIT_CONFIG_GLOBAL", "/dev/null"},
          {"GIT_CONFIG_NOSYSTEM", "1"}
        ],
        fn {key, value} -> System.get_env(key) == value end
      )

    extra =
      [{"GIT_NO_REPLACE_OBJECTS", "1"}] ++
        safety ++ if(index, do: [{"GIT_INDEX_FILE", index}], else: [])

    run!("git", ["-C", workspace | args], stderr_to_stdout: true, env: removed ++ extra)
  end

  defp run!(command, args, options) do
    case System.cmd(command, args, options) do
      {output, 0} ->
        output

      {_, status} ->
        raise "#{command} failed with exit #{status}; inspect the workspace before retrying"
    end
  end
end

if System.get_env("FACTORY_HANDOFF_TEST") != "1" do
  {options, remaining, invalid} =
    OptionParser.parse(System.argv(),
      strict: [
        workspace: :string,
        issue_id: :string,
        base_commit: :string,
        diff_hash: :string,
        message: :string,
        preview: :boolean
      ]
    )

  try do
    if remaining != [] or invalid != [], do: raise("Unexpected arguments")

    if options[:preview] do
      diff =
        FactoryCommit.preview!(options[:workspace], options[:issue_id], options[:base_commit])

      if diff == "", do: raise("No changes to review")
      IO.write(diff)
      IO.puts("\nReviewed snapshot SHA-256: #{FactoryCommit.digest(diff)}")
    else
      commit =
        FactoryCommit.commit!(
          options[:workspace],
          options[:issue_id],
          options[:base_commit],
          options[:diff_hash],
          options[:message]
        )

      IO.puts("Operator-created commit: #{commit}")
    end
  rescue
    error ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
