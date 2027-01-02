# Public Hex dependencies for offline workers

The operator stages an exact public Hex lockfile through a local Nexus CE raw proxy. The worker installs the resulting bundle in its isolated Mix project with Hex offline and the existing sandbox network restrictions. Use this for a clean worker checkout or for verification of a stopped run's reviewed lockfile.

## Start a factory run with Hex dependencies

Add `--hex-project console` to the coordinator's [`start` command](AS-56-PREFLIGHT.md#coordinated-single-issue-run) (evaluation reference) for a project under `console/`. Use `--hex-project .` for a repository-root Mix project. Set the run root in the private factory data directory outside worker write access. The coordinator fetches the current base, checks and stages that project's `mix.lock` through local Nexus, and passes the bundle path to the sandboxed worker. Failed intake stops the run before the worker starts. The worker uses the verified offline installer from that project's directory.

A dependency change made during a run needs a new intake for the changed lock. The manual staging commands below also support an existing stopped run.

## Stage and install

Use Hex 2.7.0 with Elixir 1.19.5 or 1.20.5 on Erlang/OTP 28. Stage from a trusted factory checkout. Pass the worker's lockfile as data and choose a new absolute bundle path in an operator-owned directory outside the worker's writable workspace.

```sh
mise exec erlang@28 elixir@1.19.5-otp-28 -- \
  elixir scripts/factory_hex_intake.exs \
  stage /path/to/mix.lock /path/to/new-bundle \
  http://127.0.0.1:18081/repository/factory-hex
```

The intake verifies Hex's signed package records, matches both release checksums, and checks the signed publication time, advisories, and retirement status. The default seven-day cooldown is in audit mode. Recent releases are printed and recorded in the receipt. Set `FACTORY_HEX_COOLDOWN_MODE=enforce` on the operator command or coordinator to block those releases. An operator can pass a cooldown length from 1 to 90 days as the final staging argument. Advisories, retirements, missing evidence, and checksum failures block staging in both modes.

Registry metadata for optional dependencies helps the offline solver. The only archives staged are the exact versions in the checked lockfile. The receipt records the lock digest, package checksums, check time, and cooldown findings. An interrupted directory without a receipt cannot be installed.

Run this from the isolated project's directory with the bundle available to read. Mix evaluates the project's code during installation, so use the worker sandbox or an isolated verifier.

```sh
elixir /path/to/factory/scripts/factory_hex_intake.exs install /path/to/approved-bundle
```

The installer verifies the lock digest and requires a receipt checked within the last 24 hours. Start a new intake if the lock changes or the receipt ages out. Keep the original bundle outside worker write access and make any writable copies per run. The installer disables Mix's host-wide concurrency lock for its child command because Mix may need a TCP socket to take that lock. Use one dependency installation at a time per isolated workspace. For offline compile and tests in that workspace, use Elixir 1.20.5 and set `MIX_OS_CONCURRENCY_LOCK=0` for the sandboxed invocation. Mix can report that its optional event subscription was denied. A Phoenix smoke test that opens a localhost listener needs a runner with a separate listener permission.

## Local Nexus setup

The Mac evaluation uses an ARM64 image pinned to Nexus 3.98.3. Sonatype lists a security mitigation in 3.98.2, so the newer security-patched image was selected for the service. The Hex release cooldown is enforced separately by the operator-side intake. Review the [Sonatype CE terms](https://links.sonatype.com/products/nxrm/ce-eula), [mandatory telemetry documentation](https://help.sonatype.com/en/nexus-repository-telemetry.html), and [release notes](https://help.sonatype.com/en/nexus-repository-3-98-0-release-notes.html) before provisioning a new instance.

```sh
docker run -d --name software-factory-nexus \
  -p 127.0.0.1:18081:8081 \
  --mount type=volume,source=software-factory-nexus,target=/nexus-data \
  --memory=4g --log-opt max-size=10m --log-opt max-file=3 \
  sonatype/nexus3@sha256:ce396cea860c84e39afa7ac54142e46706914867f590cc8ad5dd6398dc965a82
```

Finish [onboarding](https://help.sonatype.com/en/ce-onboarding.html), rotate the initial admin password, and create a file blob store `factory-hex` with a 1,024 MB space-used soft quota. Create the `factory-hex` raw proxy for `https://repo.hex.pm`. Set content and metadata maximum age to zero for upstream revalidation, and disable negative caching. The repository's allow routing rule covers only `/packages/<name>` and `/tarballs/<name>-<version>.tar`. Grant the anonymous principal only `nx-repository-view-raw-factory-hex-read`. Keep the administrator password with the operator.

Schedule `Repository - Delete unused components` daily for the `factory-hex` repository with 30 days since last use, then `Admin - Compact blob store` for the matching blob store. The quota gives an alert. The Docker engine's disk budget governs available space. Intake bounds the number of lock entries and limits staged archives to 128 MiB per bundle. Retain approved bundles only for the runs that need them.

## Native build artifacts

The Hex bundle contains package archives, not additional native build artifacts
that packages download during compilation. For example, `lazy_html` uses an
`elixir_make` precompiled NIF or fetches Lexbor sources. An offline worker needs
those inputs staged separately; a successful offline `mix deps.get` alone does
not prove an offline build. Do not expose the worker to the network to fill
this gap.

In the AS-111 operator proof, the Apple Silicon `lazy_html` 0.1.17 NIF was
downloaded directly from its release URL and checked against `checksum.exs` in
the signed, lock-verified Hex package. With that artifact supplied through
`ELIXIR_MAKE_CACHE_DIR`, a clean checkout built and passed 40 tests in a Codex
macOS sandbox whose outbound network probe failed. This was a manual proof, not
an automated intake or service-dispatch feature. The binary was not mirrored by
Nexus; production use still needs a reviewed artifact intake, integrity and
platform checks, and sandbox handoff.

Re-proved on 2027-01-02 against a freshly staged bundle
(`as-111-lock-20270102`) for the current `console/mix.lock`: `mix deps.get`
offline from the bundle, then `mix test` in a network-disabled Codex sandbox
with `MIX_OS_CONCURRENCY_LOCK=0` and the checksum-verified NIF in
`ELIXIR_MAKE_CACHE_DIR` — 45 tests passed. The sandboxed invocation still
needs `MIX_OS_CONCURRENCY_LOCK=0`; Mix reports its optional event
subscription denied, which is harmless.

## Verification

In enforcement mode, the live Nexus check rejected the saved AS-85 lock at Phoenix 1.8.17. In audit mode, Nexus supplied the same 15 locked packages after the advisory and checksum checks. The receipt recorded three releases younger than seven days. A clean workspace installed the exact lock offline, compiled the console, and passed all five console tests. A separate sandboxed check reached the console over IPv4 loopback.
