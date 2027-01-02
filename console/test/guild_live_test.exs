defmodule FactoryConsole.GuildLiveTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint FactoryConsole.Endpoint

  test "guild shows one verified quest, provenance, and the persistent worker" do
    {:ok, _view, html} = live(build_conn(), "/guild")

    assert html =~ "Agent Guild"
    assert html =~ "worker:builder-1"
    assert html =~ "State: verified"
    assert html =~ "criterion.accepted"
    assert html =~ "Human acceptance is unknown"
  end

  test "guild shows a real quest-bearing run from configured roots" do
    root =
      Path.join(System.tmp_dir!(), "guild-live-#{System.unique_integer([:positive])}")

    dir = Path.join(root, "AS-180-0123456789abcdef")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "run-state.json"), Jason.encode!(real_state()))

    previous = Application.get_env(:factory_console, :run_roots)
    Application.put_env(:factory_console, :run_roots, [root])

    on_exit(fn ->
      Application.put_env(:factory_console, :run_roots, previous || [])
      File.rm_rf!(root)
    end)

    {:ok, _view, html} = live(build_conn(), "/guild")

    assert html =~ "Quest AS-180 (real run AS-180-0123456789abcdef)"
    assert html =~ "Attempt 1: codex gpt-6.1-terra (openai)"
    assert html =~ "Attempt 2: codex glimmer1.5:30b-128k (local)"
    assert html =~ "Quest state: unverified"
  end

  defp real_state do
    attempt = fn number, model, provider ->
      %{
        "attempt" => number,
        "status" => "finished",
        "worker" => %{
          "worker_id" => "worker-0123456789abcdef",
          "assignment" => %{
            "harness" => "codex",
            "model" => model,
            "provider" => provider,
            "source" => "dispatch"
          }
        }
      }
    end

    %{
      "schema_version" => 1,
      "run_id" => "AS-180-0123456789abcdef",
      "issue_key" => "AS-180",
      "status" => "delivering",
      "attempts" => [
        attempt.(1, "gpt-6.1-terra", "openai"),
        attempt.(2, "glimmer1.5:30b-128k", "local")
      ],
      "quest" => %{
        "schema_version" => 1,
        "status" => "unverified",
        "outcome" => %{
          "id" => "linear:11111111-1111-1111-1111-111111111111",
          "criteria_revision" => "crit-v1",
          "required_criteria" => ["first"],
          "policy_version" => "factory-outcome@1",
          "repository_id" => "123456",
          "pr_number" => 42,
          "base_ref" => "main",
          "candidate_sha" => String.duplicate("a", 40),
          "required_checks" => [%{"workflow" => "Quality", "job" => "Repository quality"}]
        },
        "observations" => []
      }
    }
  end
end
