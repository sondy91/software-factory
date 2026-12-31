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

    qa =
      cond do
        context[:fail_qa] -> "exit 1"
        context[:mutate_qa] -> "echo altered > task.txt"
        true -> "exit 0"
      end

    File.write!(Path.join(root, "package.json"), ~s({"scripts":{"qa":"#{qa}"}}))
    File.write!(Path.join(root, "task.txt"), "before\n")
    git(root, ["add", "."])
    git(root, ["commit", "-qm", "chore: baseline"])
    base = git(root, ["rev-parse", "HEAD"]) |> String.trim()
    git(root, ["switch", "-qc", "factory-eval/#{@issue}"])
    File.write!(Path.join(root, "task.txt"), "after\n")
    digest = FactoryCommit.preview!(root, @issue, base) |> FactoryCommit.digest()
    %{root: root, base: base, digest: digest}
  end

  test "commits the exact reviewed diff after QA", c do
    commit = FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == commit
    assert String.trim(git(c.root, ["rev-parse", "HEAD^"])) == c.base
    assert git(c.root, ["status", "--porcelain"]) == ""
  end

  test "container adoption rejects worker Git metadata before executing it", c do
    marker = Path.join(c.root, "host-hook-ran")
    hook = Path.join(c.root, "fixture-fsmonitor")
    File.write!(hook, "#!/bin/sh\ntouch '#{marker}'\n")
    File.chmod!(hook, 0o700)
    git(c.root, ["config", "core.fsmonitor", hook])

    assert_raise RuntimeError, ~r/Container adoption disabled/, fn ->
      FactoryCommit.preview_container!(c.root, @issue, c.base)
    end

    assert_raise RuntimeError, ~r/Container adoption disabled/, fn ->
      FactoryCommit.commit_container!(c.root, @issue, c.base, c.digest)
    end

    refute File.exists?(marker)
  end

  @tag fail_qa: true
  test "unattended commit records the screened diff without running QA", c do
    commit = FactoryCommit.commit_unattended!(c.root, @issue, c.base, c.digest, "docs: task")
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == commit
    assert String.trim(git(c.root, ["rev-parse", "HEAD^"])) == c.base
  end

  test "unattended commit refuses hooks and unexpected Git configuration", c do
    hook = Path.join(c.root, ".git/hooks/pre-commit")
    File.mkdir_p!(Path.dirname(hook))
    File.write!(hook, "#!/bin/sh\nexit 0\n")

    attempt = fn ->
      FactoryCommit.commit_unattended!(c.root, @issue, c.base, c.digest, "fix: x")
    end

    assert_raise RuntimeError, ~r/unexpected Git configuration/, attempt
    File.rm!(hook)
    git(c.root, ["config", "core.fsmonitor", "true"])
    assert_raise RuntimeError, ~r/unexpected Git configuration/, attempt
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  test "refuses to adopt a worker mirror", c do
    assert_raise RuntimeError, ~r/Mirror adoption retired/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, c.root)
    end

    assert_raise RuntimeError, ~r/Mirror adoption retired/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "fix: update task", c.root)
    end

    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  test "rejects a changed snapshot including a newly added file", c do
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

    assert_raise RuntimeError, ~r/reviewed hash/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end

    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  test "reviews and commits added and renamed files", c do
    File.rename!(Path.join(c.root, "task.txt"), Path.join(c.root, "renamed.txt"))
    File.write!(Path.join(c.root, "new file.txt"), "new content\n")
    diff = FactoryCommit.preview!(c.root, @issue, c.base)
    assert diff =~ "new file.txt"
    assert diff =~ "renamed.txt"
    assert diff =~ "task.txt"
    assert git(c.root, ["diff", "--cached", "--name-only"]) == ""

    commit =
      FactoryCommit.commit!(c.root, @issue, c.base, FactoryCommit.digest(diff), "docs: add files")

    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == commit
    assert File.read!(Path.join(c.root, "new file.txt")) == "new content\n"
  end

  test "includes modes and hostile-looking names but not ignored files", c do
    File.write!(Path.join(c.root, ".gitignore"), "ignored\n")
    File.write!(Path.join(c.root, "ignored"), "not for the commit\n")
    File.write!(Path.join(c.root, "--odd name"), "new\n")
    File.chmod!(Path.join(c.root, "--odd name"), 0o755)
    diff = FactoryCommit.preview!(c.root, @issue, c.base)
    assert diff =~ "--odd name"
    assert diff =~ "new file mode 100755"
    refute diff =~ "not for the commit"

    FactoryCommit.commit!(
      c.root,
      @issue,
      c.base,
      FactoryCommit.digest(diff),
      "docs: add executable"
    )

    assert git(c.root, ["ls-files", "--", "ignored"]) == ""
  end

  test "rejects new symlinks without staging them", c do
    File.ln_s!("/etc/passwd", Path.join(c.root, "link"))

    assert_raise RuntimeError, ~r/symlinks/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base)
    end

    assert git(c.root, ["diff", "--cached", "--name-only"]) == ""
  end

  test "ignores inherited Git directory and index overrides", c do
    old_dir = System.get_env("GIT_DIR")
    old_index = System.get_env("GIT_INDEX_FILE")

    on_exit(fn ->
      if old_dir, do: System.put_env("GIT_DIR", old_dir), else: System.delete_env("GIT_DIR")

      if old_index,
        do: System.put_env("GIT_INDEX_FILE", old_index),
        else: System.delete_env("GIT_INDEX_FILE")
    end)

    System.put_env("GIT_DIR", "/nonexistent/parent-hook-git")
    System.put_env("GIT_INDEX_FILE", "/nonexistent/parent-hook-index")
    assert FactoryCommit.preview!(c.root, @issue, c.base) |> FactoryCommit.digest() == c.digest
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
    output =
      ExUnit.CaptureIO.capture_io(fn ->
        assert_raise RuntimeError, ~r/npm failed.*commit was not created/, fn ->
          FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
        end
      end)

    assert output =~ "Running npm run qa..."
    assert output =~ "exit 1"
    assert git(c.root, ["diff", "--cached", "--name-only"]) == ""
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  test "manual QA ignores factory delivery settings and prints a short result" do
    {root, base, digest} =
      fixture(
        "node -e \"const bad=['FACTORY_AUTO_DELIVER','LINEAR_API_KEY','CODEX_HOME'].filter(k=>process.env[k]); if(bad.length){console.error(bad.join(',')); process.exit(2)} console.log('✔ every passing test'); console.log('ℹ tests 98'); console.log('ℹ pass 98')\""
      )

    previous =
      for key <- ~w(FACTORY_AUTO_DELIVER LINEAR_API_KEY CODEX_HOME),
          do: {key, System.get_env(key)}

    on_exit(fn ->
      for {key, value} <- previous do
        if value, do: System.put_env(key, value), else: System.delete_env(key)
      end
    end)

    System.put_env("FACTORY_AUTO_DELIVER", "1")
    System.put_env("LINEAR_API_KEY", "fixture-key")
    System.put_env("CODEX_HOME", "/tmp/factory-codex")

    output =
      ExUnit.CaptureIO.capture_io(fn ->
        FactoryCommit.commit!(root, @issue, base, digest, "docs: improve instructions")
      end)

    assert output =~ "Running npm run qa..."
    assert output =~ "npm run qa passed (98 tests)."
    refute output =~ "every passing test"
    assert String.trim(git(root, ["rev-parse", "HEAD"])) != base
  end

  test "failed QA prints the failing checks and leaves the workspace uncommitted" do
    {root, base, digest} =
      fixture(
        "node -e \"console.log('✔ quiet pass'); console.log('✖ failing tests:'); console.log('✖ sample check failed'); process.exit(1)\""
      )

    output =
      ExUnit.CaptureIO.capture_io(fn ->
        assert_raise RuntimeError, ~r/npm failed.*commit was not created/, fn ->
          FactoryCommit.commit!(root, @issue, base, digest, "docs: improve instructions")
        end
      end)

    assert output =~ "✖ failing tests:"
    assert output =~ "sample check failed"
    refute output =~ "npm run qa passed"
    assert git(root, ["diff", "--cached", "--name-only"]) == ""
    assert String.trim(git(root, ["rev-parse", "HEAD"])) == base
  end

  @tag :mutate_qa
  test "rejects changes introduced by the quality gate without touching the index", c do
    assert_raise RuntimeError, ~r/reviewed hash/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end

    assert git(c.root, ["diff", "--cached", "--name-only"]) == ""
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
    assert File.read!(Path.join(c.root, "task.txt")) == "altered\n"
  end

  defp fixture(qa) do
    root = Path.join(System.tmp_dir!(), "factory-commit-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    git(root, ["init", "-q"])
    git(root, ["config", "user.name", "Test"])
    git(root, ["config", "user.email", "test@example.com"])
    File.write!(Path.join(root, "package.json"), JSON.encode!(%{scripts: %{qa: qa}}))
    File.write!(Path.join(root, "task.txt"), "before\n")
    git(root, ["add", "."])
    git(root, ["commit", "-qm", "chore: baseline"])
    base = git(root, ["rev-parse", "HEAD"]) |> String.trim()
    git(root, ["switch", "-qc", "factory-eval/#{@issue}"])
    File.write!(Path.join(root, "task.txt"), "after\n")
    digest = FactoryCommit.preview!(root, @issue, base) |> FactoryCommit.digest()
    {root, base, digest}
  end

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end
