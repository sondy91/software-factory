System.put_env("FACTORY_HANDOFF_TEST", "1")
Code.require_file("commit_factory_result.exs", __DIR__)
ExUnit.start()

defmodule FactoryCommitTest do
  use ExUnit.Case, async: false
  @issue "1179832d-62b7-4a9a-98ce-8c5ffb185d47"

  setup context do
    root = Path.join(System.tmp_dir!(), "factory-commit-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    git(root, ["init", "-q"])
    git(root, ["config", "user.name", "Test"])
    git(root, ["config", "user.email", "test@example.com"])
    qa = if context[:fail_qa], do: "exit 1", else: "exit 0"
    File.write!(Path.join(root, "package.json"), ~s({"scripts":{"qa":"#{qa}"}}))
    File.write!(Path.join(root, "task.txt"), "before\n")
    git(root, ["add", "."])
    git(root, ["commit", "-qm", "chore: baseline"])
    base = git(root, ["rev-parse", "HEAD"]) |> String.trim()
    git(root, ["switch", "-qc", "factory-eval/#{@issue}"])
    File.write!(Path.join(root, "task.txt"), "after\n")
    diff = git(root, ["diff", "--binary", "--no-ext-diff", "HEAD", "--"])
    digest = :crypto.hash(:sha256, diff) |> Base.encode16(case: :lower)
    %{root: root, base: base, digest: digest}
  end

  test "commits the exact reviewed diff after QA", c do
    commit = FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == commit
    assert String.trim(git(c.root, ["rev-parse", "HEAD^"])) == c.base
    assert git(c.root, ["status", "--porcelain"]) == ""
  end

  test "rejects a changed diff and untracked files", c do
    assert_raise RuntimeError, ~r/reviewed hash/, fn ->
      FactoryCommit.commit!(
        c.root,
        @issue,
        c.base,
        String.duplicate("0", 64),
        "docs: improve instructions"
      )
    end

    File.write!(Path.join(c.root, "extra"), "unexpected")

    assert_raise RuntimeError, ~r/Untracked/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end

    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  test "rejects a wrong branch or pre-staged changes", c do
    git(c.root, ["switch", "-qc", "wrong-branch"])

    assert_raise RuntimeError, ~r/branch or base/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end

    git(c.root, ["switch", "-q", "factory-eval/#{@issue}"])
    git(c.root, ["add", "task.txt"])

    assert_raise RuntimeError, ~r/Index must be clean/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end
  end

  @tag :fail_qa
  test "does not stage or commit when QA fails", c do
    assert_raise RuntimeError, ~r/npm failed/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end

    assert git(c.root, ["diff", "--cached", "--name-only"]) == ""
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end
