# Standalone scripts need no Mix project, Hex packages, or compilation artifacts.
# Isolate the tests from the launching worker's model and Codex settings and
# apply the offline safeguards before any test file loads.
Code.require_file("standalone_test_env.exs", __DIR__)
StandaloneTestEnv.isolate!()

{_, diagnostics} =
  Code.with_diagnostics([log: true], fn ->
    for test <- Path.wildcard(Path.join(__DIR__, "*_test.exs")) do
      Code.require_file(test)
    end
  end)

# Includes diagnostics from the implementation scripts required by each suite.
# Halt before ExUnit's at_exit callback can turn a warning into a successful run.
if Enum.any?(diagnostics, &(&1.severity == :warning)) do
  IO.puts(:stderr, "Standalone Elixir compilation emitted warnings")
  System.halt(1)
end
