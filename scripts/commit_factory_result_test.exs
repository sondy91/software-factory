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

  test "adopts atomic commits from a mirror clone", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])
    File.write!(Path.join(mirror, "task.txt"), "after\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: update task value"])
    expected = String.trim(git(mirror, ["rev-parse", "HEAD"]))

    assert FactoryCommit.digest(FactoryCommit.preview!(c.root, @issue, c.base, mirror)) ==
             c.digest

    commit =
      FactoryCommit.commit!(
        c.root,
        @issue,
        c.base,
        c.digest,
        "docs: improve instructions",
        mirror
      )

    assert commit == expected
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == expected
    assert String.trim(git(c.root, ["rev-parse", "HEAD^"])) == c.base
  end

  test "rejects adoption when the mirror advances after preview", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])
    File.write!(Path.join(mirror, "task.txt"), "after\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: update task value"])
    reviewed = String.trim(git(mirror, ["rev-parse", "HEAD"]))

    assert FactoryCommit.digest(FactoryCommit.preview!(c.root, @issue, c.base, mirror)) ==
             c.digest

    # Unreviewed advance after the previewed head was validated.
    File.write!(Path.join(mirror, "task.txt"), "unreviewed\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: unreviewed change"])

    assert String.trim(git(mirror, ["rev-parse", "HEAD"])) != reviewed

    assert_raise RuntimeError,
                 ~r/Workspace tree differs from mirror HEAD|differs from the reviewed hash|changed during adoption/,
                 fn ->
                   FactoryCommit.commit!(
                     c.root,
                     @issue,
                     c.base,
                     c.digest,
                     "docs: improve instructions",
                     mirror
                   )
                 end

    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
  end

  test "rejects a mirror whose tree differs from the workspace", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])
    File.write!(Path.join(mirror, "task.txt"), "different\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: update task value"])

    assert_raise RuntimeError, ~r/differs from mirror HEAD/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, mirror)
    end
  end

  test "rejects an empty mirror", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])

    assert_raise RuntimeError, ~r/no worker commits/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, mirror)
    end
  end

  test "rejects a mirror on the wrong branch", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["switch", "-qc", "main"])
    File.write!(Path.join(mirror, "task.txt"), "after\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: update task value"])

    assert_raise RuntimeError, ~r/Mirror branch does not match/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, mirror)
    end
  end

  test "rejects a mirror whose base is not an ancestor", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])
    git(mirror, ["checkout", "-q", "--orphan", "orphan"])
    git(mirror, ["rm", "-qrf", "."])
    File.write!(Path.join(mirror, "task.txt"), "after\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: update task value"])
    git(mirror, ["branch", "-f", "factory-eval/#{@issue}", "HEAD"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])

    assert_raise RuntimeError, ~r/base does not match/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, mirror)
    end
  end

  test "rejects a mirror with a non-semantic commit message", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])
    File.write!(Path.join(mirror, "task.txt"), "after\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "update task value"])

    assert_raise RuntimeError, ~r/semantic conventional message/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, mirror)
    end
  end

  test "rejects a mirror containing a merge commit", c do
    mirror =
      Path.join(
        System.tmp_dir!(),
        "factory-mirror-test-#{System.unique_integer([:positive])}-#{:crypto.strong_rand_bytes(4) |> Base.encode16(case: :lower)}"
      )

    git(c.root, ["clone", "--no-local", "--quiet", c.root, mirror])
    git(mirror, ["config", "user.name", "Test"])
    git(mirror, ["config", "user.email", "test@example.com"])
    git(mirror, ["checkout", "-q", "factory-eval/#{@issue}"])
    File.write!(Path.join(mirror, "task.txt"), "after\n")
    git(mirror, ["add", "task.txt"])
    git(mirror, ["commit", "-qm", "fix: update task value"])
    git(mirror, ["switch", "-qc", "side"])
    File.write!(Path.join(mirror, "side.txt"), "side\n")
    git(mirror, ["add", "side.txt"])
    git(mirror, ["commit", "-qm", "feat: add side file"])
    git(mirror, ["switch", "-q", "factory-eval/#{@issue}"])
    git(mirror, ["merge", "-q", "--no-ff", "-m", "feat: merge side branch", "side"])

    assert_raise RuntimeError, ~r/Merge commits are not allowed/, fn ->
      FactoryCommit.preview!(c.root, @issue, c.base, mirror)
    end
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
    assert_raise RuntimeError, ~r/npm failed/, fn ->
      FactoryCommit.commit!(c.root, @issue, c.base, c.digest, "docs: improve instructions")
    end

    assert git(c.root, ["diff", "--cached", "--name-only"]) == ""
    assert String.trim(git(c.root, ["rev-parse", "HEAD"])) == c.base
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

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end
