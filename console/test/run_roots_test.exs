defmodule FactoryConsole.RunRootsTest do
  use ExUnit.Case, async: true

  alias FactoryConsole.RunRoots

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "factory-console-#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root}
  end

  test "maps a real-format run directory without inventing test, CI, or PR evidence", %{
    root: root
  } do
    write_run(Path.join(root, "AS-999-abc123"), %{
      "issue" => "AS-999",
      "status" => "ready",
      "summary" => "Documented the selected run.",
      "tests" => "npm run qa passed. SECRET-TOKEN-xyz",
      "improvement" => "none"
    })

    assert {[%{id: "AS-999-abc123", issue: "AS-999", source: :local_file} = run], []} =
             RunRoots.load([root])

    assert run.stage == :uncertain
    assert run.tests == :missing
    assert run.ci == :missing
    assert run.pr == nil
    assert run.attempt == nil
    assert run.commit == "60e231433521ead6b58d05ca7e5f239d5827810e"
    assert %DateTime{} = run.observed_at
  end

  test "reads the attempt number from durable run-state.json when present", %{root: root} do
    dir = Path.join(root, "AS-999-abc123")
    write_run(dir, %{"issue" => "AS-999", "status" => "ready", "summary" => "ok"})

    write_json(Path.join(dir, "run-state.json"), %{
      "schema_version" => 1,
      "attempts" => [
        %{"attempt" => 1, "status" => "finished"},
        %{"attempt" => 2, "status" => "running"}
      ]
    })

    assert {[%{attempt: 2}], []} = RunRoots.load([root])

    File.write!(Path.join(dir, "run-state.json"), ~s({"schema_version": 2, "attempts": []}))
    assert {[], [%{reason: reason}]} = RunRoots.load([root])
    assert reason =~ "schema v1"
  end

  test "a parent root loads every run subdirectory and keeps sibling errors", %{root: root} do
    write_run(Path.join(root, "AS-999-a"), %{
      "issue" => "AS-999",
      "status" => "blocked",
      "summary" => "Prerequisite missing.",
      "improvement" => "Install the prerequisite first."
    })

    bad = Path.join(root, "AS-998-b")
    File.mkdir_p!(bad)
    write_json(Path.join(bad, "run.json"), %{"issue_key" => "AS-998", "issue_id" => "x"})
    File.write!(Path.join(bad, "report.json"), "{not json")

    assert {[run], [error]} = RunRoots.load([root])
    assert run.issue == "AS-999"
    assert run.stage == :blocked
    assert run.problem == "Prerequisite missing."
    assert run.remedy == "Install the prerequisite first."
    assert error.reason =~ "malformed"
  end

  test "rejects relative, missing, and symlinked roots", %{root: root} do
    assert {[], [%{reason: reason}]} = RunRoots.load(["relative/runs"])
    assert reason =~ "absolute"

    missing = Path.join(root, "nope")
    assert {[], [%{path: ^missing}]} = RunRoots.load([missing])

    real = Path.join(root, "real")
    File.mkdir_p!(real)
    link = Path.join(root, "link")
    File.ln_s!(real, link)
    assert {[], [%{reason: reason}]} = RunRoots.load([link])
    assert reason =~ "symlinked"
  end

  test "rejects a symlinked record file", %{root: root} do
    write_run(root, %{"issue" => "AS-999", "status" => "ready", "summary" => "ok"})

    target = Path.join(root, "elsewhere.json")
    File.write!(target, ~s({"issue":"AS-999","status":"ready","summary":"ok"}))
    File.rm!(Path.join(root, "report.json"))
    File.ln_s!(target, Path.join(root, "report.json"))

    assert {[], [%{reason: reason}]} = RunRoots.load([root])
    assert reason =~ "symlinked"
  end

  test "rejects oversized, mismatched, and missing reports", %{root: root} do
    write_run(root, %{"issue" => "AS-998", "status" => "ready", "summary" => "wrong issue"})
    write_json(Path.join(root, "run.json"), %{"issue_key" => "AS-999", "issue_id" => "uuid"})
    assert {[], [%{reason: reason}]} = RunRoots.load([root])
    assert reason =~ "does not match"

    write_run(root, %{"issue" => "AS-999", "status" => "ready", "summary" => "ok"})
    File.write!(Path.join(root, "report.json"), String.duplicate("x", 300_000))
    assert {[], [%{reason: reason}]} = RunRoots.load([root])
    assert reason =~ "size bound"

    write_run(root, %{"issue" => "AS-999", "status" => "ready", "summary" => "ok"})
    File.rm!(Path.join(root, "report.json"))
    assert {[], [%{reason: reason}]} = RunRoots.load([root])
    assert reason =~ "missing"
  end

  test "rejects a symlinked run directory and keeps the good run", %{root: root} do
    write_run(Path.join(root, "AS-999-a"), %{
      "issue" => "AS-999",
      "status" => "ready",
      "summary" => "ok"
    })

    File.ln_s!(root, Path.join(root, "AS-998-link"))

    assert {[run], [error]} = RunRoots.load([root])
    assert run.issue == "AS-999"
    assert error.reason =~ "symlinked run directory"
  end

  test "returns every bad run error, not only the first", %{root: root} do
    for {name, issue} <- [{"AS-998-a", "AS-998"}, {"AS-997-b", "AS-997"}] do
      dir = Path.join(root, name)
      File.mkdir_p!(dir)
      write_json(Path.join(dir, "run.json"), %{"issue_key" => issue, "issue_id" => "x"})
      File.write!(Path.join(dir, "report.json"), "{not json")
    end

    assert {[], errors} = RunRoots.load([root])
    assert length(errors) == 2
    assert Enum.all?(errors, &(&1.reason =~ "malformed"))
  end

  test "drops non-Linear issue URLs and case variants of none", %{root: root} do
    write_run(Path.join(root, "AS-999-a"), %{
      "issue" => "AS-999",
      "status" => "ready",
      "summary" => "ok",
      "improvement" => "None"
    })

    write_json(Path.join(root, "AS-999-a/run.json"), %{
      "issue_key" => "AS-999",
      "issue_id" => "uuid",
      "issue_url" => "https://evil.example.com/issue/AS-999"
    })

    assert {[run], []} = RunRoots.load([root])
    assert run.issue_url == nil
    assert run.proposal == nil
  end

  defp write_run(dir, report) when is_map(report) do
    write_run(dir, "AS-999-abc123", report)
  end

  defp write_run(dir, name, report) do
    File.mkdir_p!(dir)

    write_json(Path.join(dir, "run.json"), %{
      "issue_key" => report["issue"],
      "issue_id" => "uuid-#{name}",
      "issue_url" => "https://linear.app/austins-personal-workspace/issue/#{report["issue"]}",
      "base" => "main"
    })

    write_json(Path.join(dir, "report.json"), report)

    write_json(Path.join(dir, "commit.json"), %{
      "commit" => "60e231433521ead6b58d05ca7e5f239d5827810e"
    })

    write_json(Path.join(dir, "operator-review.json"), %{"issue" => report["issue"]})
    :ok
  end

  defp write_json(path, data), do: File.write!(path, Jason.encode!(data))
end
