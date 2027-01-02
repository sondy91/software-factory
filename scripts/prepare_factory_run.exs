defmodule FactoryPrepare do
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @repo ~r/\A[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+\z/
  @sha ~r/\A[0-9a-f]{40}\z/

  def prepare!(repo, base, issue, scratch, remote) do
    unless valid?(@repo, repo) and valid?(@uuid, issue) and is_binary(base) and
             is_binary(scratch) and Path.type(scratch) == :absolute and is_binary(remote),
           do:
             raise(
               "Provide repository owner/name, base branch, issue UUID and absolute scratch path"
             )

    run!("git", ["check-ref-format", "--branch", base])

    case File.lstat(scratch) do
      {:error, :enoent} -> :ok
      _ -> raise "Scratch path already exists; preserve and reconcile it instead of overwriting"
    end

    unless File.dir?(Path.dirname(scratch)), do: raise("Scratch parent directory does not exist")

    {_, parent_status} =
      System.cmd("git", ["-C", Path.dirname(scratch), "rev-parse", "--show-toplevel"],
        stderr_to_stdout: true,
        env: git_env()
      )

    unless parent_status != 0, do: raise("Scratch must be outside an existing Git checkout")
    run!("git", ["clone", "--no-checkout", "--no-tags", "--", remote, scratch])
    git!(scratch, ["fetch", "--no-tags", "origin", "refs/heads/#{base}"])
    commit = git!(scratch, ["rev-parse", "FETCH_HEAD^{commit}"]) |> String.trim()
    unless valid?(@sha, commit), do: raise("Fetched base is not a full commit SHA")
    git!(scratch, ["checkout", "--detach", commit])

    for {key, value} <- [
          {"repository", repo},
          {"base", base},
          {"issue", issue},
          {"commit", commit}
        ] do
      git!(scratch, ["config", "--local", "factory.#{key}", value])
    end

    verify!(scratch, issue, remote)
  end

  def verify!(scratch, issue, remote) do
    unless valid?(@uuid, issue), do: raise("Invalid issue UUID")

    get = fn key ->
      git!(scratch, ["config", "--local", "--get", "factory.#{key}"]) |> String.trim()
    end

    repo = get.("repository")
    base = get.("base")
    selected_issue = get.("issue")
    commit = get.("commit")

    unless valid?(@repo, repo) and valid?(@sha, commit) and selected_issue == issue,
      do: raise("Prepared repository, issue, or commit is invalid")

    run!("git", ["check-ref-format", "--branch", base])

    unless String.trim(git!(scratch, ["remote", "get-url", "origin"])) == remote and
             String.trim(git!(scratch, ["rev-parse", "HEAD"])) == commit and
             String.trim(git!(scratch, ["status", "--porcelain=v1", "--untracked-files=all"])) ==
               "",
           do: raise("Scratch remote, HEAD, or clean state changed; reconcile before dispatch")

    {_, branch_status} =
      System.cmd("git", ["-C", scratch, "symbolic-ref", "-q", "HEAD"],
        stderr_to_stdout: true,
        env: git_env()
      )

    unless branch_status == 1,
      do: raise("Prepared scratch must remain detached at the recorded base")

    remote_ref =
      git!(scratch, ["ls-remote", "--refs", "origin", "refs/heads/#{base}"]) |> String.trim()

    unless remote_ref == "#{commit}\trefs/heads/#{base}",
      do: raise("Remote base changed since preparation; preserve work and prepare again")

    %{repository: repo, base: base, issue: issue, commit: commit, scratch: scratch}
  end

  def repository!(scratch),
    do: git!(scratch, ["config", "--local", "--get", "factory.repository"]) |> String.trim()

  defp valid?(regex, value) when is_binary(value), do: Regex.match?(regex, value)
  defp valid?(_, _), do: false
  defp git!(scratch, args), do: run!("git", ["-C", scratch | args])

  defp git_env do
    safety_overrides =
      Enum.filter(
        [
          {"GIT_ALLOW_PROTOCOL", "file"},
          {"GIT_CONFIG_GLOBAL", "/dev/null"},
          {"GIT_CONFIG_NOSYSTEM", "1"}
        ],
        fn {key, value} -> System.get_env(key) == value end
      )

    Enum.map(System.get_env(), fn {key, _} -> {key, nil} end)
    |> Enum.filter(fn {key, _} -> String.starts_with?(key, "GIT_") end)
    |> Kernel.++([{"GIT_NO_REPLACE_OBJECTS", "1"}] ++ safety_overrides)
  end

  defp run!(cmd, args) do
    # Run from a neutral directory: a worktree's .git file may point outside
    # the caller's allowed paths, and repository discovery from the cwd would
    # then fail before any explicit -C path is used.
    case System.cmd(cmd, args, stderr_to_stdout: true, env: git_env(), cd: System.tmp_dir!()) do
      {out, 0} ->
        out

      {_, status} ->
        raise "#{cmd} failed (exit #{status}); preserve any partial scratch checkout and inspect it"
    end
  end
end

if System.get_env("FACTORY_PREPARE_TEST") != "1" do
  {options, rest, invalid} =
    OptionParser.parse(System.argv(),
      strict: [
        repo: :string,
        base: :string,
        issue_id: :string,
        scratch: :string,
        verify: :boolean
      ]
    )

  try do
    if rest != [] or invalid != [], do: raise("Unexpected arguments")

    result =
      if options[:verify] do
        repo = FactoryPrepare.repository!(options[:scratch])

        FactoryPrepare.verify!(
          options[:scratch],
          options[:issue_id],
          "git@github.com:#{repo}.git"
        )
      else
        FactoryPrepare.prepare!(
          options[:repo],
          options[:base],
          options[:issue_id],
          options[:scratch],
          "git@github.com:#{options[:repo]}.git"
        )
      end

    IO.puts(
      "Prepared #{result.repository} #{result.base} at #{result.commit} for #{result.issue} in #{result.scratch}"
    )
  rescue
    e ->
      IO.puts(:stderr, Exception.message(e))
      System.halt(1)
  end
end
