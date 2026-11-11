System.put_env("FACTORY_PREPARE_TEST", "1")
Code.require_file("prepare_factory_run.exs", __DIR__)
ExUnit.start()

defmodule FactoryPrepareTest do
  use ExUnit.Case, async: false
  @issue "efe98c50-30a7-4c30-bfd3-7da10bde96e1"
  @repo "sondy91/software-factory"

  setup do
    root = Path.join(System.tmp_dir!(), "factory-prepare-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    remote = Path.join(root, "remote.git")
    source = Path.join(root, "source")
    {_, 0} = System.cmd("git", ["init", "--bare", "-q", remote])
    {_, 0} = System.cmd("git", ["init", "-q", source])
    git(source, ["config", "user.name", "Test"])
    git(source, ["config", "user.email", "test@example.com"])
    File.write!(Path.join(source, "task"), "old\n")
    git(source, ["add", "."])
    git(source, ["commit", "-qm", "chore: initial"])
    git(source, ["branch", "-M", "main"])
    git(source, ["push", "-q", remote, "HEAD:refs/heads/main"])
    stale = String.trim(git(source, ["rev-parse", "HEAD"]))
    File.write!(Path.join(source, "task"), "latest\n")
    git(source, ["commit", "-qam", "docs: update"])
    latest = String.trim(git(source, ["rev-parse", "HEAD"]))
    git(source, ["push", "-q", remote, "HEAD:refs/heads/main"])

    %{
      root: root,
      remote: remote,
      source: source,
      stale: stale,
      latest: latest,
      scratch: Path.join(root, "scratch")
    }
  end

  test "fetches the latest base into an isolated clean checkout", c do
    File.write!(Path.join(c.source, "task"), "uncommitted user work\n")
    result = FactoryPrepare.prepare!(@repo, "main", @issue, c.scratch, c.remote)
    assert result.commit == c.latest
    refute result.commit == c.stale
    assert File.read!(Path.join(c.scratch, "task")) == "latest\n"
    assert FactoryPrepare.verify!(c.scratch, @issue, c.remote).commit == c.latest
    assert File.read!(Path.join(c.source, "task")) == "uncommitted user work\n"
  end

  test "does not overwrite an existing checkout or allow a dirty scratch", c do
    FactoryPrepare.prepare!(@repo, "main", @issue, c.scratch, c.remote)

    assert_raise RuntimeError, ~r/already exists/, fn ->
      FactoryPrepare.prepare!(@repo, "main", @issue, c.scratch, c.remote)
    end

    File.write!(Path.join(c.scratch, "task"), "uncommitted\n")

    assert_raise RuntimeError, ~r/clean state changed/, fn ->
      FactoryPrepare.verify!(c.scratch, @issue, c.remote)
    end

    assert File.read!(Path.join(c.scratch, "task")) == "uncommitted\n"
  end

  test "stops if the remote base advances or issue differs", c do
    FactoryPrepare.prepare!(@repo, "main", @issue, c.scratch, c.remote)

    assert_raise RuntimeError, ~r/issue/, fn ->
      FactoryPrepare.verify!(c.scratch, "11111111-1111-1111-1111-111111111111", c.remote)
    end

    File.write!(Path.join(c.source, "task"), "newer\n")
    git(c.source, ["commit", "-qam", "docs: newer"])
    git(c.source, ["push", "-q", c.remote, "HEAD:refs/heads/main"])

    assert_raise RuntimeError, ~r/Remote base changed/, fn ->
      FactoryPrepare.verify!(c.scratch, @issue, c.remote)
    end

    assert String.trim(git(c.scratch, ["rev-parse", "HEAD"])) == c.latest
  end

  test "rejects checked-out branches and mismatched remote", c do
    FactoryPrepare.prepare!(@repo, "main", @issue, c.scratch, c.remote)

    assert_raise RuntimeError, ~r/Scratch remote/, fn ->
      FactoryPrepare.verify!(c.scratch, @issue, "/unexpected")
    end

    git(c.scratch, ["switch", "-qc", "existing-branch"])

    assert_raise RuntimeError, ~r/detached/, fn ->
      FactoryPrepare.verify!(c.scratch, @issue, c.remote)
    end
  end

  test "does not create scratch directories inside an existing checkout", c do
    path = Path.join(c.source, "nested")

    assert_raise RuntimeError, ~r/outside an existing Git checkout/, fn ->
      FactoryPrepare.prepare!(@repo, "main", @issue, path, c.remote)
    end

    refute File.exists?(path)
  end

  test "invalid branches fail before creating a scratch directory", c do
    assert_raise RuntimeError, ~r/git failed/, fn ->
      FactoryPrepare.prepare!(@repo, "bad branch", @issue, c.scratch, c.remote)
    end

    refute File.exists?(c.scratch)
  end

  test "ignores inherited Git directory and index overrides", c do
    FactoryPrepare.prepare!(@repo, "main", @issue, c.scratch, c.remote)
    old_dir = System.get_env("GIT_DIR")
    old_index = System.get_env("GIT_INDEX_FILE")

    on_exit(fn ->
      if old_dir, do: System.put_env("GIT_DIR", old_dir), else: System.delete_env("GIT_DIR")

      if old_index,
        do: System.put_env("GIT_INDEX_FILE", old_index),
        else: System.delete_env("GIT_INDEX_FILE")
    end)

    System.put_env("GIT_DIR", "/nonexistent/factory-hook-git-dir")
    System.put_env("GIT_INDEX_FILE", "/nonexistent/factory-hook-index")
    assert FactoryPrepare.verify!(c.scratch, @issue, c.remote).commit == c.latest
  end

  defp git(root, args) do
    {output, 0} = System.cmd("git", ["-C", root | args], stderr_to_stdout: true)
    output
  end
end
