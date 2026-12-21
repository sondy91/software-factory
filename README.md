# Software Factory

A personal software factory that turns opted-in Linear issues into reviewable GitHub pull requests with evidence from tests and CI.

**Status:** a pinned, patched Symphony evaluation has run selected issues on macOS. Operators have reviewed and committed worker results, and the Elixir publisher has pushed a branch and opened a draft PR using the real GitHub CLI. The local coordinator connects these steps with explicit review and publication gates. Worker proposals can be preserved in a private operator review record; see the [review boundaries](docs/AS-56-PREFLIGHT.md#worker-proposals-for-austins-review). A local Phoenix/LiveView foundation serves a placeholder for the synthetic operator console. The project name is provisional.

Follow the [independent review procedure](docs/INDEPENDENT-REVIEW.md) before handing a candidate to Austin.

## Direction

- Evaluate upstream OpenAI Symphony before deciding whether to adapt it or build a custom Elixir service.
- Use Elixir/OTP for orchestration and Phoenix/LiveView for browser controls.
- Begin with Codex, one controller, a dedicated scratch workspace on the current Mac, and one sandbox repository.
- Add a Go CLI and Charm terminal interface when operational needs justify them.
- Introduce remote workers and gRPC through a measured protocol evaluation.
- Hand off at a draft PR with passing required checks and evidence for human review. Automatic merging is a later, separately authorized policy.

These are proposed architectural choices, not claims about completed functionality. See [the initial decision record](docs/decisions/0001-factory-boundaries.md).

## Start here

1. Review the [architecture and run lifecycle](docs/ARCHITECTURE.md).
2. Read the [phased delivery plan](docs/PLAN.md) and [evaluation instructions](docs/AS-56-PREFLIGHT.md).
3. Use the compact workflow in [AGENTS.md](AGENTS.md) and the [transition gates](docs/WORKFLOW.md) for Linear operations.
4. Follow [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) when making changes.

Use the [local queue](docs/AS-56-PREFLIGHT.md#automatic-pickup) to pick up `factory-run` issues in Todo and hand their results to an operator for review. The [macOS service](docs/FACTORY-SERVICE.md) can poll the queue at login and adopt passing releases from `main` between runs.

The proposed [operator console and authorization plan](docs/OPERATOR-CONSOLE-PLAN.md) covers UI inspiration, a read-only first slice, and later approval and broker boundaries.

The [scoped access handoff](docs/SCOPED-ACCESS.md) preserves bounded worker requests and separates operator decisions for a fixed read of the approved base revision. It also supports one explicitly approved fresh-session worker continuation with preserved lineage and no automatic retry. It requires an isolated operator runtime and is not a credential broker.

Use [public Hex dependency intake](docs/HEX-DEPENDENCY-INTAKE.md) to stage a checked lockfile through the local Nexus cache for offline installation in a worker.

## Tracking

- [Linear project: Software Factory](https://linear.app/austins-personal-workspace/project/software-factory-e5edc669c648)
- [AS-55: architecture and planning foundation](https://linear.app/austins-personal-workspace/issue/AS-55/define-the-software-factory-architecture-and-phased-delivery-plan)
- [AS-56: first macOS evaluation](https://linear.app/austins-personal-workspace/issue/AS-56/evaluate-pinned-symphony-on-macos-with-one-issue-to-pr-run)
- [Original design conversation](https://chatgpt.com/share/6ae94710-6a2c-83ea-923b-309cedd4998d)

The repository is private on [GitHub](https://github.com/sondy91/software-factory). Planning work uses the branch named by AS-55, which tracks the planning PR. Team AS currently has no cycles configured; both issues have Medium priority and no cycle.

## First milestone

Prove one explicitly selected issue can reach a draft PR with passing required CI, reproducible setup, logs, measured resource use, and an honest restart/recovery report. Record the upstream commit and choose reuse versus custom implementation from that evidence.

## Repository layout

```text
docs/
  ARCHITECTURE.md       Initial deployment, future boundaries, and run lifecycle
  PLAN.md               Phase gates and first evaluation checklist
  WORKFLOW.md           Linear transition gates and context policy
  decisions/            Architectural decision records
  diagrams/             Standalone Mermaid sources
scripts/                Evaluation handoff and development checks
console/                Local Phoenix/LiveView foundation and synthetic run snapshots
```

See the [console setup](console/README.md) for local serving and checks. Set up the repository quality tooling with:

```sh
npm ci --ignore-scripts
pre-commit install
npm run qa
```

Node.js 24+, Go (for managed security/workflow hooks), and pre-commit are development dependencies, not the factory application stack. Gitleaks staged scanning, actionlint, formatting, Markdown lint, local links, Mermaid syntax/source consistency, and checker regression tests run locally and through the `Repository quality` CI check. CI also runs standalone Elixir formatting, compiler warning checks, and preparation/handoff/publisher ExUnit tests (`npm run qa:elixir`), and scans full reachable Git history with Gitleaks. See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and limits. Every factory issue is assigned to Austin; the existing project issues have been verified.

## References

- [Symphony specification](https://github.com/openai/symphony/blob/main/SPEC.md) and [Elixir implementation](https://github.com/openai/symphony/tree/main/elixir)
- [Phoenix releases](https://phoenix.hexdocs.pm/releases.html) and [LiveView](https://phoenix-live-view.hexdocs.pm/welcome.html)
- [Charm Bubble Tea](https://github.com/charmbracelet/bubbletea)
- [gRPC concepts](https://grpc.io/docs/what-is-grpc/core-concepts/)
- [OpenHands agent SDK](https://github.com/OpenHands/software-agent-sdk)

References point to moving upstream documents. The evaluation pins the code actually executed. This project is licensed under [Apache-2.0](LICENSE). The Symphony evaluation patch contains upstream code context; see [NOTICE](NOTICE) for the pinned source and attribution. The full upstream checkout remains separate.

## Local Codex handoff

Use the [operator handoff](docs/LOCAL-HANDOFF.md) to checkpoint a stopped task and continue on the same branch with the loaded MTPLX model. Other providers are disabled for this handoff.
