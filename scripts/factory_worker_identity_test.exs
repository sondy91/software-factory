Code.require_file("factory_worker_identity.exs", __DIR__)
Code.require_file("factory_run_state.exs", __DIR__)
ExUnit.start()

defmodule FactoryWorkerIdentityTest do
  use ExUnit.Case

  @worker_id "worker-0123456789abcdef"
  @t1 ~U[2026-12-31 10:00:00Z]
  @t2 ~U[2026-12-31 11:30:00Z]
  @t3 ~U[2026-12-31 12:00:00Z]
  @base String.duplicate("a", 40)

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "worker-identity-#{Base.encode16(:crypto.strong_rand_bytes(6))}"
      )

    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir}
  end

  defp profile(opts \\ []),
    do:
      FactoryWorkerIdentity.new!(
        "Factory Worker",
        "worker",
        [worker_id: @worker_id, now: @t1] ++ opts
      )

  test "new profile has a stable logical id and displays id, name, and role" do
    profile = profile()

    assert profile["worker_id"] == @worker_id and profile["name"] == "Factory Worker" and
             profile["role"] == "worker" and profile["assignments"] == []

    assert FactoryWorkerIdentity.display(profile) ==
             "#{@worker_id} (Factory Worker, worker)"

    assert {:ok, record} = FactoryWorkerIdentity.attribution(profile)

    assert record["worker_id"] == @worker_id and record["name"] == "Factory Worker" and
             record["role"] == "worker" and not Map.has_key?(record, "assignment")

    assert {:error, :invalid_role} = FactoryWorkerIdentity.new("Worker", "admin")
    assert {:error, :invalid_name} = FactoryWorkerIdentity.new("  ", "worker")

    assert {:error, :invalid_worker_id} =
             FactoryWorkerIdentity.new("Worker", "worker", worker_id: "codex-1")
  end

  test "assign records each runtime separately with source and timestamps" do
    {:ok, profile} =
      FactoryWorkerIdentity.assign(
        profile(),
        %{
          "harness" => "codex",
          "provider" => "hosted",
          "model" => "gpt-5.1-codex",
          "host" => "this-mac",
          "session_id" => "session-1"
        },
        source: "dispatch",
        assignment_id: "assignment-1111111111111111",
        now: @t1
      )

    assert profile["worker_id"] == @worker_id and profile["name"] == "Factory Worker"
    [assignment] = FactoryWorkerIdentity.assignments(profile)

    assert assignment["harness"] == "codex" and assignment["provider"] == "hosted" and
             assignment["model"] == "gpt-5.1-codex" and assignment["source"] == "dispatch" and
             assignment["assigned_at"] == DateTime.to_iso8601(@t1)

    assert {:ok, profile} =
             FactoryWorkerIdentity.end_assignment(profile, "assignment-1111111111111111",
               now: @t2
             )

    assert hd(FactoryWorkerIdentity.assignments(profile))["ended_at"] ==
             DateTime.to_iso8601(@t2)

    assert {:error, :already_ended} =
             FactoryWorkerIdentity.end_assignment(profile, "assignment-1111111111111111",
               now: @t2
             )

    assert {:error, :unknown_assignment} =
             FactoryWorkerIdentity.end_assignment(profile, "assignment-2222222222222222",
               now: @t2
             )

    assert {:ok, record} =
             FactoryWorkerIdentity.attribution(profile, "assignment-1111111111111111")

    assert record["assignment"]["session_id"] == "session-1"

    assert {:error, :unknown_assignment} =
             FactoryWorkerIdentity.attribution(profile, "assignment-2222222222222222")
  end

  test "replaying an assignment ID is idempotent and conflicting reuse is rejected" do
    runtime = %{"harness" => "codex", "model" => "gpt-5.1-codex"}
    opts = [source: "dispatch", assignment_id: "assignment-1111111111111111", now: @t1]
    assert {:ok, first} = FactoryWorkerIdentity.assign(profile(), runtime, opts)

    assert {:ok, ^first} =
             FactoryWorkerIdentity.assign(first, runtime, Keyword.put(opts, :now, @t2))

    assert {:error, :assignment_conflict} =
             FactoryWorkerIdentity.assign(first, %{runtime | "model" => "other"}, opts)

    assert {:error, :assignment_conflict} =
             FactoryWorkerIdentity.assign(
               first,
               runtime,
               Keyword.put(opts, :source, "continuation")
             )
  end

  test "assign rejects access-bearing, unknown, or empty runtimes" do
    profile = profile()

    assert {:error, :access_field_not_allowed} =
             FactoryWorkerIdentity.assign(profile, %{
               "model" => "gpt-5.1-codex",
               "api_key" => "no"
             })

    assert {:error, :access_field_not_allowed} =
             FactoryWorkerIdentity.assign(profile, %{
               "model" => "gpt-5.1-codex",
               "tool_access" => "all"
             })

    assert {:error, :unknown_runtime_field} =
             FactoryWorkerIdentity.assign(profile, %{
               "model" => "gpt-5.1-codex",
               "workspace" => "/tmp"
             })

    assert {:error, :invalid_runtime} =
             FactoryWorkerIdentity.assign(profile, %{"label" => "model-qwen"})

    assert {:error, :invalid_runtime} = FactoryWorkerIdentity.assign(profile, %{})
    assert {:error, :invalid_runtime} = FactoryWorkerIdentity.assign(profile, %{"model" => 42})

    assert {:error, :invalid_source} =
             FactoryWorkerIdentity.assign(profile, %{"model" => "m"}, source: "worker-choice")
  end

  test "profile edits change only name and role and preserve identity and history" do
    {:ok, profile} =
      FactoryWorkerIdentity.assign(profile(), %{"harness" => "codex", "model" => "gpt-5.1-codex"},
        now: @t1
      )

    {:ok, renamed} =
      FactoryWorkerIdentity.update_profile(
        profile,
        %{"name" => "Review Worker", "role" => "reviewer"},
        now: @t2
      )

    assert renamed["worker_id"] == @worker_id and renamed["name"] == "Review Worker" and
             renamed["role"] == "reviewer" and renamed["created_at"] == profile["created_at"] and
             renamed["assignments"] == profile["assignments"]

    for changes <- [
          %{"worker_id" => "worker-ffffffffffffffff"},
          %{"credentials" => "hosted"},
          %{"tool_access" => "all"},
          %{"approval_required" => false},
          %{"model" => "other"},
          %{}
        ] do
      assert {:error, _} = FactoryWorkerIdentity.update_profile(profile, changes, now: @t2),
             inspect(changes)
    end

    assert {:error, :invalid_role} =
             FactoryWorkerIdentity.update_profile(profile, %{"role" => "admin"}, now: @t2)
  end

  test "authorization is a fixed controller policy across identity, role, and runtime changes" do
    before = FactoryWorkerIdentity.authorization(profile())

    {:ok, profile} =
      FactoryWorkerIdentity.assign(profile(), %{"harness" => "grok", "model" => "grok-4.7"},
        now: @t1
      )

    {:ok, profile} =
      FactoryWorkerIdentity.update_profile(profile, %{"name" => "Other", "role" => "reviewer"},
        now: @t2
      )

    other =
      FactoryWorkerIdentity.new!("Someone Else", "worker",
        worker_id: "worker-aaaaaaaaaaaaaaaa",
        now: @t1
      )

    for candidate <- [profile, other] do
      assert FactoryWorkerIdentity.authorization(candidate) == before
      assert before["credentials"] == "controller_only"
      assert before["tool_access"] == "harness_sandbox_default"
      assert before["approval_required"] == true
    end
  end

  test "history survives a restart and distinguishes provider and model changes", %{dir: dir} do
    _created =
      FactoryWorkerIdentity.create!(dir, "Factory Worker", "worker",
        worker_id: @worker_id,
        now: @t1
      )

    assert Bitwise.band(File.stat!(FactoryWorkerIdentity.store_path(dir, @worker_id)).mode, 0o777) ==
             0o600

    assert_raise RuntimeError, fn ->
      FactoryWorkerIdentity.create!(dir, "Again", "worker", worker_id: @worker_id, now: @t1)
    end

    {:ok, profile} =
      FactoryWorkerIdentity.record_assignment!(
        dir,
        @worker_id,
        %{
          "harness" => "codex",
          "provider" => "hosted",
          "model" => "gpt-5.1-codex",
          "host" => "this-mac",
          "session_id" => "session-1"
        },
        source: "dispatch",
        assignment_id: "assignment-1111111111111111",
        now: @t1
      )

    # Restart: reload from disk instead of reusing the in-memory profile.
    assert {:ok, ^profile} = FactoryWorkerIdentity.load(dir, @worker_id)

    {:ok, _profile} =
      FactoryWorkerIdentity.record_assignment!(
        dir,
        @worker_id,
        %{
          "harness" => "codex",
          "provider" => "ollama",
          "model" => "qwen4:35b",
          "host" => "this-mac",
          "session_id" => "session-2",
          "label" => "model-qwen"
        },
        source: "fallback",
        assignment_id: "assignment-2222222222222222",
        now: @t2
      )

    assert {:ok, reloaded} = FactoryWorkerIdentity.load(dir, @worker_id)
    assert reloaded["worker_id"] == @worker_id and length(reloaded["assignments"]) == 2

    [first, second] = reloaded["assignments"]

    assert {first["provider"], first["model"], first["session_id"], first["source"]} ==
             {"hosted", "gpt-5.1-codex", "session-1", "dispatch"}

    assert {second["provider"], second["model"], second["session_id"], second["source"]} ==
             {"ollama", "qwen4:35b", "session-2", "fallback"}

    assert first["assigned_at"] != second["assigned_at"]
    assert FactoryWorkerIdentity.load(dir, "worker-bbbbbbbbbbbbbbbb") == :error

    assert {:error, :no_profile} =
             FactoryWorkerIdentity.record_assignment!(dir, "worker-bbbbbbbbbbbbbbbb", %{
               "model" => "m"
             })
  end

  test "two run-state attempts share the logical worker id across a restart", %{dir: dir} do
    run_dir = Path.join(dir, "run")
    File.mkdir_p!(run_dir)

    record = %{
      "issue_id" => "11111111-1111-1111-1111-111111111111",
      "issue_key" => "AS-110",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => @base
    }

    state = FactoryRunState.create!(run_dir, record)

    {:ok, profile} =
      FactoryWorkerIdentity.assign(
        profile(),
        %{
          "harness" => "codex",
          "provider" => "hosted",
          "model" => "gpt-5.1-codex",
          "session_id" => "session-1"
        },
        source: "dispatch",
        assignment_id: "assignment-1111111111111111",
        now: @t1
      )

    {:ok, first} =
      FactoryWorkerIdentity.attempt_attribution(profile, "assignment-1111111111111111")

    assert not Map.has_key?(first, "schema_version")
    assert first["worker_id"] == @worker_id

    {:ok, state} =
      FactoryRunState.record_attempt(state, %{"base_sha" => @base, "worker" => first}, now: @t1)

    {:ok, state} = FactoryRunState.finish_attempt(state, "interrupted", now: @t2)
    FactoryRunState.save!(run_dir, state)

    # Restart: both the profile and the run state come back from disk.
    {:ok, state} = FactoryRunState.load(run_dir)

    {:ok, profile} =
      FactoryWorkerIdentity.assign(
        profile,
        %{
          "harness" => "grok",
          "provider" => "grok",
          "model" => "grok-4.7",
          "session_id" => "session-2"
        },
        source: "fallback",
        assignment_id: "assignment-2222222222222222",
        now: @t3
      )

    {:ok, second} =
      FactoryWorkerIdentity.attempt_attribution(profile, "assignment-2222222222222222")

    {:ok, state} =
      FactoryRunState.record_attempt(state, %{"base_sha" => @base, "worker" => second}, now: @t3)

    FactoryRunState.save!(run_dir, state)

    {:ok, reloaded} = FactoryRunState.load(run_dir)
    assert length(reloaded["attempts"]) == 2

    [attempt_one, attempt_two] = reloaded["attempts"]
    assert attempt_one["worker"]["worker_id"] == attempt_two["worker"]["worker_id"]
    assert attempt_one["worker"]["assignment"]["model"] == "gpt-5.1-codex"
    assert attempt_two["worker"]["assignment"]["model"] == "grok-4.7"

    assert attempt_one["worker"]["assignment"]["provider"] !=
             attempt_two["worker"]["assignment"]["provider"]
  end

  test "run-state rejects worker attribution carrying access or a bad identity" do
    record = %{
      "issue_id" => "11111111-1111-1111-1111-111111111111",
      "issue_key" => "AS-110",
      "repo" => "sondy91/software-factory",
      "base" => "main",
      "base_sha" => @base
    }

    dir =
      Path.join(
        System.tmp_dir!(),
        "worker-run-state-#{Base.encode16(:crypto.strong_rand_bytes(6))}"
      )

    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)

    state = FactoryRunState.create!(dir, record)

    bad = %{"worker_id" => "codex-1", "name" => "Worker", "role" => "worker"}

    assert {:error, :invalid_worker} =
             FactoryRunState.record_attempt(state, %{"base_sha" => @base, "worker" => bad})

    smuggled = %{
      "worker_id" => @worker_id,
      "name" => "Worker",
      "role" => "worker",
      "credentials" => "hosted"
    }

    assert {:error, :invalid_worker} =
             FactoryRunState.record_attempt(state, %{"base_sha" => @base, "worker" => smuggled})
  end
end
