# Standalone scripts need no Mix project, Hex packages, or compilation artifacts.
# Refuse network Git transports even if a test accidentally uses a real remote.
System.put_env("GIT_ALLOW_PROTOCOL", "file")
System.put_env("GIT_CONFIG_GLOBAL", "/dev/null")
System.put_env("GIT_CONFIG_NOSYSTEM", "1")
System.put_env("npm_config_offline", "true")
# Keep the operator's model settings out of the tests.
System.put_env("FACTORY_MODELS_FILE", "/nonexistent/factory-models.json")
System.delete_env("FACTORY_SIMULATE_EXHAUSTED")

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
