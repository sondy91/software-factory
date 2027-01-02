unless Code.ensure_loaded?(StandaloneTestEnv),
  do: Code.require_file("standalone_test_env.exs", __DIR__)

ExUnit.start()

defmodule StandaloneTestEnvTest do
  use ExUnit.Case, async: false

  @conflicting [
    {"FACTORY_EVAL_LOCAL_MODEL", "fixture-local"},
    {"FACTORY_EVAL_CODEX_MODEL", "fixture-hosted"},
    {"FACTORY_EVAL_CODEX_EFFORT", "high"},
    {"FACTORY_EVAL_GROK", "1"},
    {"FACTORY_EVAL_HEX_PROJECT", "/fixture/hex-project"},
    {"FACTORY_EVAL_HEX_BUNDLE", "/fixture/hex.bundle"},
    {"FACTORY_EVAL_HEX_INSTALLER", "/fixture/installer.exs"},
    {"FACTORY_EVAL_RUN_BINDING", "fixture-binding"},
    {"FACTORY_EVAL_LAUNCH_CONFIRMATION", "/fixture/confirmation.json"},
    {"FACTORY_EVAL_WORK_ROOT", "/fixture/work"},
    {"FACTORY_EVAL_CODEX_LAUNCHER", "/fixture/codex-worker.sh"},
    {"FACTORY_EVAL_CODEX_BIN", "/fixture/codex"},
    {"FACTORY_EVAL_ISSUE_ID", "fixture-issue"},
    {"FACTORY_EVAL_MODE", "queue"},
    {"FACTORY_EVAL_AUTOSTOP", "1"},
    {"FACTORY_EVAL_FUTURE_SETTING", "fixture"},
    {"CODEX_HOME", "/fixture/codex-home"},
    {"FACTORY_MODEL_LABEL", "model-fixture"},
    {"FACTORY_SIMULATE_EXHAUSTED", "1"},
    {"FACTORY_MODELS_FILE", "/fixture/models.json"},
    {"GIT_ALLOW_PROTOCOL", "https"},
    {"GIT_CONFIG_GLOBAL", "/fixture/global.gitconfig"},
    {"GIT_CONFIG_NOSYSTEM", "0"},
    {"npm_config_offline", "false"},
    {"STANDALONE_TEST_ENV_SENTINEL", "keep"}
  ]

  test "the runner leaves no worker model or Codex settings for tests" do
    for {key, value} <- @conflicting, do: System.put_env(key, value)
    StandaloneTestEnv.isolate!()

    leftovers =
      for {key, _value} <- System.get_env(),
          String.starts_with?(key, "FACTORY_EVAL_") do
        key
      end

    assert leftovers == []
    assert System.get_env("FACTORY_MODEL_LABEL") == nil
    assert System.get_env("FACTORY_MODELS_FILE") == "/nonexistent/factory-models.json"
    assert System.get_env("FACTORY_SIMULATE_EXHAUSTED") == nil
  end

  test "isolate! clears conflicting worker settings and keeps offline safeguards" do
    dir =
      Path.join(System.tmp_dir!(), "standalone-test-env-#{System.unique_integer([:positive])}")

    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)

    child = Path.join(dir, "isolate.exs")

    File.write!(child, """
    Code.require_file("standalone_test_env.exs", System.fetch_env!("STANDALONE_TEST_ENV_DIR"))
    StandaloneTestEnv.isolate!()

    for {key, _value} <- System.get_env(), String.starts_with?(key, "FACTORY_EVAL_") do
      raise("worker setting leaked: " <> key)
    end

    for key <- ~w(CODEX_HOME FACTORY_MODEL_LABEL FACTORY_SIMULATE_EXHAUSTED) do
      unless System.get_env(key) == nil, do: raise("worker setting leaked: " <> key)
    end

    unless System.get_env("FACTORY_MODELS_FILE") == "/nonexistent/factory-models.json",
      do: raise("model file safeguard was weakened")

    unless System.get_env("GIT_ALLOW_PROTOCOL") == "file",
      do: raise("Git protocol safeguard was weakened")

    unless System.get_env("GIT_CONFIG_GLOBAL") == "/dev/null",
      do: raise("Git global config safeguard was weakened")

    unless System.get_env("GIT_CONFIG_NOSYSTEM") == "1",
      do: raise("Git system config safeguard was weakened")

    unless System.get_env("npm_config_offline") == "true",
      do: raise("npm offline safeguard was weakened")

    unless System.get_env("STANDALONE_TEST_ENV_SENTINEL") == "keep",
      do: raise("unrelated environment was not preserved")

    unless System.get_env("HOME") == "/fixture/home",
      do: raise("HOME was not preserved")

    IO.puts("isolated")
    """)

    env =
      @conflicting ++
        [{"STANDALONE_TEST_ENV_DIR", __DIR__}, {"HOME", "/fixture/home"}]

    assert {"isolated\n", 0} =
             System.cmd(System.find_executable("elixir"), [child],
               env: env,
               stderr_to_stdout: true
             )
  end
end
