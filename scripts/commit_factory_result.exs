defmodule FactoryCommit do
  @uuid ~r/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
  @sha ~r/\A[0-9a-f]{40}\z/
  @digest ~r/\A[0-9a-f]{64}\z/
  @message ~r/\A(feat|fix|chore|docs|style|refactor|perf|test): [^\n]+\z/

  def commit!(workspace, issue, base, digest, message) do
    unless is_binary(workspace) and valid?(@uuid, issue) and valid?(@sha, base) and
             valid?(@digest, digest) and valid?(@message, message) do
      raise "Provide a workspace, issue UUID, full base SHA, reviewed SHA-256 and conventional commit message"
    end

    verify!(workspace, issue, base, digest)
    run!("npm", ["run", "qa"], cd: workspace, into: IO.stream(:stdio, :line))
    verify!(workspace, issue, base, digest)
    git!(workspace, ["add", "-u", "--", "."])
    git!(workspace, ["commit", "-m", message])
    String.trim(git!(workspace, ["rev-parse", "HEAD"]))
  end

  defp verify!(workspace, issue, base, digest) do
    unless String.trim(git!(workspace, ["branch", "--show-current"])) == "factory-eval/#{issue}" and
             String.trim(git!(workspace, ["rev-parse", "HEAD"])) == base do
      raise "Worker branch or base does not match"
    end

    if String.trim(git!(workspace, ["diff", "--cached", "--name-only"])) != "",
      do: raise("Index must be clean")

    if String.trim(git!(workspace, ["ls-files", "--others", "--exclude-standard"])) != "",
      do: raise("Untracked files require review")

    diff = git!(workspace, ["diff", "--binary", "--no-ext-diff", "HEAD", "--"])
    actual = :crypto.hash(:sha256, diff) |> Base.encode16(case: :lower)

    unless diff != "" and actual == digest,
      do: raise("Working diff differs from the reviewed hash")

    git!(workspace, ["diff", "--check"])
    :ok
  end

  defp valid?(regex, value) when is_binary(value), do: Regex.match?(regex, value)
  defp valid?(_, _), do: false
  defp git!(workspace, args), do: run!("git", ["-C", workspace | args], stderr_to_stdout: true)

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
        message: :string
      ]
    )

  try do
    if remaining != [] or invalid != [], do: raise("Unexpected arguments")

    commit =
      FactoryCommit.commit!(
        options[:workspace],
        options[:issue_id],
        options[:base_commit],
        options[:diff_hash],
        options[:message]
      )

    IO.puts("Operator-created commit: #{commit}")
  rescue
    error ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
