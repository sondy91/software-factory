defmodule StandaloneTestEnv do
  @moduledoc """
  Isolate standalone Elixir tests from the worker that may launch them.

  `check_factory_scripts.exs` can run inside a worker, inheriting that
  run's model and Codex settings. Tests spawn child processes that inherit
  the BEAM environment, so a local-model, hosted-model, Grok, Hex-bundle,
  or launch-binding setting leaks into fixtures that set only their own
  `HOME`, `CODEX_HOME`, and `PATH`. For example, an ambient
  `FACTORY_EVAL_LOCAL_MODEL` makes hosted `run-symphony-eval.sh` launches
  demand a credential-free `CODEX_HOME` beside the work root and makes a
  hosted `codex-worker.sh` launch refuse its pinned hosted model.

  Delete every `FACTORY_EVAL_*` setting (by prefix, so settings added
  for later workers are isolated too), the worker's `CODEX_HOME`, and
  `FACTORY_MODEL_LABEL`. The existing offline safeguards are applied
  here too and must not be weakened: network Git transports, global and
  system Git configuration, npm offline mode, the operator's model file,
  and simulated usage exhaustion.

  Only those settings are touched. `HOME`, `PATH`, and unrelated
  environment variables are preserved.
  """

  @worker_keys ~w(CODEX_HOME FACTORY_MODEL_LABEL FACTORY_SIMULATE_EXHAUSTED)

  def isolate! do
    for {key, _value} <- System.get_env(),
        String.starts_with?(key, "FACTORY_EVAL_") do
      System.delete_env(key)
    end

    for key <- @worker_keys, do: System.delete_env(key)

    System.put_env("FACTORY_MODELS_FILE", "/nonexistent/factory-models.json")
    System.put_env("GIT_ALLOW_PROTOCOL", "file")
    System.put_env("GIT_CONFIG_GLOBAL", "/dev/null")
    System.put_env("GIT_CONFIG_NOSYSTEM", "1")
    System.put_env("npm_config_offline", "true")
    :ok
  end
end
