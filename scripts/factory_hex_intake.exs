defmodule FactoryHexIntake do
  @moduledoc false
  @compile {:no_warn_undefined, [Hex, Hex.Repo, Hex.SCM, Hex.State, Hex.Registry.Server]}
  alias Hex.Registry.Server, as: Registry

  @hex_version "2.7.0"
  @repo "hexpm"
  @receipt_lifetime 86_400
  @max_bundle_bytes 128 * 1024 * 1024
  @checksum ~r/\A[0-9a-f]{64}\z/
  @package ~r/\A[a-z][a-z0-9_]{0,63}\z/
  @mirror ~r/\Ahttp:\/\/127\.0\.0\.1:([0-9]{1,5})\/repository\/factory-hex\z/
  @local_nexus "http://127.0.0.1:18081/repository/factory-hex"

  def worker_env!(scratch, root, project, stage \\ &stage_for_worker!/2)
  def worker_env!(_scratch, _root, nil, _stage), do: []

  def worker_env!(scratch, root, project, stage) do
    project_dir = project_directory!(scratch, project)
    lock = Path.join(project_dir, "mix.lock")
    bundle = Path.join(root, "hex-intake")
    :ok = stage.(lock, bundle)

    entries = [
      {"FACTORY_EVAL_HEX_PROJECT", project},
      {"FACTORY_EVAL_HEX_BUNDLE", bundle},
      {"FACTORY_EVAL_HEX_INSTALLER", __ENV__.file},
      {"HEX_HOME", Path.join(bundle, "hex")},
      {"HEX_MIRROR_URL", @local_nexus},
      {"HEX_OFFLINE", "1"}
    ]

    [
      {~c"FACTORY_HEX_INTAKE_TEST", false}
      | Enum.map(entries, fn {name, value} ->
          {String.to_charlist(name), String.to_charlist(value)}
        end)
    ]
  end

  defp project_directory!(scratch, "."), do: scratch

  defp project_directory!(scratch, relative) do
    parts = String.split(relative, "/")

    unless Enum.all?(parts, &Regex.match?(~r/\A[A-Za-z0-9_-][A-Za-z0-9_.-]*\z/, &1)),
      do: raise("Provide a relative Hex project directory under the prepared checkout")

    Enum.reduce(parts, scratch, fn part, parent ->
      directory = Path.join(parent, part)

      unless match?({:ok, %{type: :directory}}, File.lstat(directory)),
        do: raise("The Hex project must be a real directory in the prepared checkout")

      directory
    end)
  end

  defp stage_for_worker!(lock, bundle) do
    env =
      Enum.map(
        ~w(FACTORY_HEX_INTAKE_TEST LINEAR_API_KEY GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN),
        &{&1, nil}
      )

    case System.cmd("elixir", [__ENV__.file, "stage", lock, bundle, @local_nexus],
           env: env,
           stderr_to_stdout: true
         ) do
      {output, 0} -> IO.write(output)
      {output, _} -> raise "Hex intake stopped before worker start: #{String.trim(output)}"
    end
  end

  def lock!(source) when byte_size(source) in 1..65_536 do
    case Code.string_to_quoted(source, emit_warnings: false) do
      {:ok, {:%{}, _, entries}} when length(entries) in 1..64 ->
        packages = Enum.map(entries, &lock_entry!/1)
        keys = Enum.map(packages, & &1.app)
        if length(Enum.uniq(keys)) != length(keys), do: raise("Duplicate application in lockfile")
        Enum.uniq_by(packages, &{&1.package, &1.version, &1.inner, &1.outer})

      _ ->
        raise "Expected a literal mix.lock map with 1 to 64 public Hex entries"
    end
  end

  def lock!(_), do: raise("Lockfile must contain 1 to 65,536 bytes")

  defp lock_entry!({app, {:{}, _, [:hex, package, version, inner, tools, deps, @repo, outer]}})
       when is_atom(app) and is_atom(package) and is_binary(version) and is_binary(inner) and
              is_binary(outer) and is_list(tools) and is_list(deps) do
    name = Atom.to_string(package)

    unless Regex.match?(@package, Atom.to_string(app)) and Regex.match?(@package, name) and
             byte_size(version) <= 64 and match?({:ok, _}, Version.parse(version)) and
             Regex.match?(@checksum, inner) and Regex.match?(@checksum, outer) and
             Macro.quoted_literal?(deps) and Enum.all?(tools, &is_atom/1),
           do: raise("Invalid public Hex lock entry")

    %{app: app, package: name, version: version, inner: inner, outer: outer}
  end

  defp lock_entry!(_),
    do: raise("Only literal public Hex entries with both checksums are supported")

  def mirror!(url) do
    case Regex.run(@mirror, url) do
      [_, port] ->
        unless String.to_integer(port) in 1..65_535, do: raise("Invalid Nexus port")
        url

      _ ->
        raise "Use the loopback Nexus URL http://127.0.0.1:<port>/repository/factory-hex"
    end
  end

  def cooldown!(nil), do: 7

  def cooldown!(value) do
    case Integer.parse(value) do
      {days, ""} when days in 1..90 -> days
      _ -> raise "Cooldown days must be between 1 and 90"
    end
  end

  def cooldown_mode!(nil), do: :audit
  def cooldown_mode!("audit"), do: :audit
  def cooldown_mode!("enforce"), do: :enforce
  def cooldown_mode!(_), do: raise("Set FACTORY_HEX_COOLDOWN_MODE to audit or enforce")

  def authorize!(entry, registry, now, days, mode) when mode in [:audit, :enforce] do
    %{package: name, version: version, inner: inner, outer: outer} = entry
    artifact = "#{name} #{version}"

    cond do
      registry.failed != false ->
        raise "Signed registry lookup failed for #{artifact}"

      registry.outer != Base.decode16!(outer, case: :lower) or
          registry.inner != Base.decode16!(inner, case: :lower) ->
        raise "Lockfile checksums differ from the signed registry for #{artifact}"

      not is_integer(registry.published_at) or registry.published_at <= 0 ->
        raise "Signed publication time unavailable for #{artifact}"

      registry.retired != nil or registry.advisories != [] ->
        raise "Hex reports an advisory, retirement, or unavailable audit data for #{artifact}"

      registry.published_at > now - days * 86_400 ->
        if mode == :enforce do
          raise "Release cooldown of #{days} days has not elapsed for #{artifact}"
        end

        %{package: name, version: version, eligible_at: registry.published_at + days * 86_400}

      true ->
        :ok
    end
  end

  def stage!(source_path, bundle, mirror, days, mode) do
    source = read_lock!(source_path)
    packages = lock!(source)
    mirror = mirror!(mirror)
    bundle = Path.expand(bundle)
    File.mkdir!(bundle)

    try do
      File.chmod!(bundle, 0o700)
      cache = Path.join(bundle, "hex")
      File.mkdir!(cache)
      start_hex!(cache, mirror)
      now = System.os_time(:second)

      :ok = Registry.open(check_version: false)

      findings =
        try do
          :ok = Registry.prefetch(Enum.map(packages, &{@repo, &1.package}))

          findings =
            packages
            |> Enum.map(&authorize!(&1, signed_release(&1), now, days, mode))
            |> Enum.reject(&(&1 == :ok))

          cache_solver_metadata!(packages)
          Enum.reduce(packages, 0, &fetch!/2)
          findings
        after
          :ok = Registry.close()
        end

      receipt = %{
        lock_sha256: digest(source),
        mirror: mirror,
        hex_version: @hex_version,
        checked_at: now,
        cooldown_days: days,
        cooldown_mode: mode,
        cooldown_findings: findings,
        packages: Enum.map(packages, &Map.take(&1, [:package, :version, :outer]))
      }

      File.write!(Path.join(bundle, "approved.json"), JSON.encode!(receipt), [:exclusive, :sync])

      Enum.each(findings, fn finding ->
        at = DateTime.from_unix!(finding.eligible_at)

        IO.puts(
          "Cooldown audit: #{finding.package} #{finding.version} reaches #{days} days at #{at}"
        )
      end)

      bundle
    rescue
      error ->
        File.rm_rf!(bundle)
        reraise error, __STACKTRACE__
    end
  end

  def install!(bundle) do
    require_hex!()
    receipt = bundle |> Path.join("approved.json") |> File.read!() |> JSON.decode!()
    source = read_lock!("mix.lock")

    unless receipt["hex_version"] == @hex_version and receipt["lock_sha256"] == digest(source),
      do: raise("The current mix.lock does not match the approved Hex bundle")

    checked_at = receipt["checked_at"]
    now = System.os_time(:second)

    unless is_integer(checked_at) and (now - checked_at) in 0..@receipt_lifetime,
      do: raise("The Hex bundle's advisory check has expired. Stage a fresh bundle.")

    mirror = mirror!(receipt["mirror"])
    cache = Path.expand("hex", bundle)
    configure_hex(cache, mirror, true)

    # A factory workspace is exclusive to this worker. Mix 1.19's OS lock
    # otherwise needs a TCP socket even for an offline install.
    opts = [env: [{"MIX_OS_CONCURRENCY_LOCK", "0"}], into: IO.stream(:stdio, :line)]

    case System.cmd("mix", ["deps.get", "--check-locked"], opts) do
      {_, 0} -> :ok
      {_, status} -> raise "Offline Mix dependency install failed with status #{status}"
    end
  end

  defp read_lock!(path) do
    unless match?({:ok, %{type: :regular, size: size}} when size in 1..65_536, File.lstat(path)),
      do: raise("Provide a regular mix.lock of at most 65,536 bytes")

    File.read!(path)
  end

  defp configure_hex(cache, mirror, offline) do
    for {name, _value} <- System.get_env(),
        String.starts_with?(name, "HEX_") or
          String.downcase(name) in ~w(http_proxy https_proxy all_proxy no_proxy) do
      System.delete_env(name)
    end

    System.put_env("HEX_HOME", cache)
    System.put_env("HEX_MIRROR_URL", mirror)
    System.put_env("HEX_OFFLINE", if(offline, do: "1", else: "0"))
    System.put_env("HEX_HTTP_TIMEOUT", "15")
  end

  defp require_hex! do
    :ok = Mix.start()

    unless Code.ensure_loaded?(Hex) and Hex.version() == @hex_version,
      do: raise("Install and run with Hex #{@hex_version}")
  end

  defp start_hex!(cache, mirror) do
    require_hex!()
    configure_hex(cache, mirror, false)
    {:ok, _} = Hex.start()

    unless Hex.Repo.get_repo(@repo).url == mirror and Hex.State.fetch!(:cache_home) == cache and
             Hex.State.fetch!(:unsafe_registry) == false and
             Hex.State.fetch!(:no_verify_repo_origin) == false,
           do: raise("Hex did not start with the expected mirror and signature checks")
  end

  defp signed_release(%{package: name, version: version}) do
    %{
      failed: Registry.fetch_failed?(@repo, name),
      published_at: Registry.published_at(@repo, name, version),
      retired: Registry.retired(@repo, name, version),
      advisories: Registry.advisories(@repo, name, version),
      inner: Registry.inner_checksum(@repo, name, version),
      outer: Registry.outer_checksum(@repo, name, version)
    }
  end

  defp cache_solver_metadata!(packages) do
    # Hex consults metadata for optional dependencies during offline resolution.
    # Their archives are fetched only when the checked lock explicitly lists them.
    names =
      packages
      |> Enum.flat_map(fn %{package: name, version: version} ->
        {:ok, dependencies} = Registry.dependencies(@repo, name, version)

        Enum.map(dependencies, fn dependency ->
          unless dependency.repo in [nil, @repo] and Regex.match?(@package, dependency.name),
            do: raise("The signed release references an unsupported dependency")

          dependency.name
        end)
      end)
      |> Enum.uniq()

    if length(names) > 128, do: raise("Solver metadata exceeds the intake limit")
    :ok = Registry.prefetch(Enum.map(names, &{@repo, &1}))

    Enum.each(names, fn name ->
      if Registry.fetch_failed?(@repo, name) or
           not match?({:ok, [_ | _]}, Registry.versions(@repo, name)),
         do: raise("Signed solver metadata unavailable for #{name}")
    end)
  end

  defp fetch!(%{package: name, version: version, outer: checksum}, bytes) do
    unless match?({:ok, _}, Hex.SCM.fetch(@repo, name, version)),
      do: raise("Could not fetch #{name} #{version} through Nexus")

    tarball = Hex.SCM.cache_path(@repo, name, version)
    size = File.stat!(tarball).size

    unless bytes + size <= @max_bundle_bytes and digest(File.read!(tarball)) == checksum,
      do:
        raise("Bundle size limit or tarball checksum verification failed for #{name} #{version}")

    bytes + size
  end

  defp digest(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)
end

if System.get_env("FACTORY_HEX_INTAKE_TEST") != "1" do
  try do
    case System.argv() do
      ["stage", lock, bundle, mirror | opts] when length(opts) <= 1 ->
        days = FactoryHexIntake.cooldown!(List.first(opts))
        mode = FactoryHexIntake.cooldown_mode!(System.get_env("FACTORY_HEX_COOLDOWN_MODE"))
        path = FactoryHexIntake.stage!(lock, bundle, mirror, days, mode)
        IO.puts("Approved Hex bundle: #{path}")

      ["install", bundle] ->
        FactoryHexIntake.install!(bundle)

      _ ->
        raise "Usage: stage <mix.lock> <new-bundle-path> <loopback-nexus-url> [days] or install <bundle>"
    end
  rescue
    error in [RuntimeError, File.Error, Mix.Error, JSON.DecodeError] ->
      IO.puts(:stderr, Exception.message(error))
      System.halt(1)
  end
end
