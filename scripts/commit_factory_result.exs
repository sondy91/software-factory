defmodule FactoryCommit do
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @sha ~r/\A[0-9a-f]{40}\z/
  @digest ~r/\A[0-9a-f]{64}\z/
  @message ~r/\A(feat|fix|chore|docs|style|refactor|perf|test): [^\n]+\z/

  def preview!(workspace, issue, base, mirror \\ nil) do
    unless is_binary(workspace) and valid?(@uuid, issue) and valid?(@sha, base),
      do: raise("Provide a workspace, issue UUID and full base SHA")

    unless is_nil(mirror),
      do: raise("Mirror adoption retired: worker-controlled Git metadata is not trusted")

    verify_identity!(workspace, issue, base)
    verify_clean_index!(workspace)
    snapshot!(workspace)
  end

  def commit!(workspace, issue, base, digest, message, mirror \\ nil) do
    unless valid?(@digest, digest) and valid?(@message, message),
      do: raise("Provide a reviewed SHA-256 and conventional commit message")

    verify_digest!(preview!(workspace, issue, base, mirror), digest)

    try do
      qa!(workspace)
    rescue
      error in RuntimeError ->
        message = Exception.message(error)

        if String.starts_with?(message, "npm failed"),
          do: raise(message <> "; the commit was not created"),
          else: reraise(error, __STACKTRACE__)
    end

    verify_digest!(preview!(workspace, issue, base, mirror), digest)
    record!(workspace, digest, ["commit", "-m", message])
  end

  # Unattended commit. No candidate code, hook, or signing program runs on the
  # host; GitHub CI tests the published commit.
  def commit_unattended!(workspace, issue, base, digest, message) do
    unless valid?(@digest, digest) and valid?(@message, message),
      do: raise("Provide a screened SHA-256 and conventional commit message")

    verify_unattended_git!(workspace)
    verify_digest!(preview!(workspace, issue, base), digest)

    record!(workspace, digest, [
      "-c",
      "core.hooksPath=/dev/null",
      "-c",
      "core.fsmonitor=false",
      "-c",
      "commit.gpgsign=false",
      "commit",
      "--no-verify",
      "-m",
      message
    ])
  end

  def verify_unattended_git!(workspace) do
    meta = Path.join(workspace, ".git")

    unless match?({:ok, %{type: :directory}}, File.lstat(meta)),
      do: raise("Workspace Git metadata is not a plain directory")

    keys =
      git!(workspace, [
        "config",
        "--no-includes",
        "--file",
        Path.join(meta, "config"),
        "--name-only",
        "--list"
      ])
      |> String.split("\n", trim: true)

    allowed =
      ~r/\A(core\.(repositoryformatversion|filemode|bare|logallrefupdates|ignorecase|precomposeunicode)|branch\.main\.(remote|merge)|user\.(name|email))\z/

    hooks =
      case File.ls(Path.join(meta, "hooks")) do
        {:ok, names} -> Enum.reject(names, &String.ends_with?(&1, ".sample"))
        _ -> []
      end

    unless Enum.all?(keys, &Regex.match?(allowed, &1)) and hooks == [] and
             not File.exists?(Path.join(meta, "info/attributes")),
           do: raise("Workspace has unexpected Git configuration or hooks")

    :ok
  end

  # Apply a screened repair patch to the working tree of a clean workspace.
  def apply_repair!(workspace, issue, tip, patch) do
    verify_unattended_git!(workspace)
    unless preview!(workspace, issue, tip) == "", do: raise("Workspace must be clean")
    git!(workspace, ["-c", "core.hooksPath=/dev/null", "apply", "--whitespace=nowarn", patch])
    :ok
  end

  # The whole change from `base` to the working tree, including uncommitted repairs.
  def total!(workspace, base) do
    unless valid?(@sha, base), do: raise("Provide a full base SHA")
    verify_unattended_git!(workspace)
    snapshot!(workspace, base)
  end

  defp record!(workspace, digest, command) do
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
    git!(workspace, command)
    String.trim(git!(workspace, ["rev-parse", "HEAD"]))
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

  defp snapshot!(workspace, from \\ "HEAD") do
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
        git!(workspace, ["diff", "--cached", "--raw", "--no-renames", "-z", from, "--"], index)

      entries = String.split(raw, <<0>>, trim: true) |> Enum.take_every(2)

      if Enum.any?(
           entries,
           &Regex.match?(~r/\A:(?:(?:120000|160000) [0-7]{6}|[0-7]{6} (?:120000|160000)) /, &1)
         ),
         do: raise("Changed symlinks and submodules require manual review")

      git!(workspace, ["diff", "--cached", "--check", from, "--"], index)

      git!(
        workspace,
        [
          "diff",
          "--cached",
          "--binary",
          "--no-ext-diff",
          "--no-textconv",
          "--no-renames",
          from,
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

  # Manual publish sets delivery and credential variables on the CLI process.
  # Candidate checks must not inherit them, and the operator should see the
  # result rather than the full test log.
  def qa!(workspace) do
    IO.puts("Running npm run qa...")

    {output, status} =
      System.cmd("npm", ["run", "qa"],
        cd: workspace,
        stderr_to_stdout: true,
        env: [
          {"LINEAR_API_KEY", nil},
          {"CODEX_HOME", nil},
          {"FACTORY_AUTO_DELIVER", nil}
        ]
      )

    if status == 0 do
      IO.puts(qa_passed(output))
    else
      IO.write(qa_failure(output))
      raise "npm failed with exit #{status}; quality checks failed"
    end
  end

  defp qa_passed(output) do
    case Regex.run(~r/ℹ tests (\d+)/, output) do
      [_, count] -> "npm run qa passed (#{count} tests)."
      _ -> "npm run qa passed."
    end
  end

  defp qa_failure(output) do
    text = String.trim(output)

    excerpt =
      case String.split(text, "\n✖ failing tests:") do
        [_only] -> text |> String.split("\n") |> Enum.take(-40) |> Enum.join("\n")
        parts -> "✖ failing tests:" <> List.last(parts)
      end

    if excerpt == "", do: "npm run qa failed with no output.\n", else: excerpt <> "\n"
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
