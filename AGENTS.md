# Agent instructions

Start a new session with `G'day Govna!`. Apply the global instructions in `/Users/austinsonderman/AGENTS.md` while working on this machine.

## Read first

- [README.md](README.md): current status and tracking.
- [docs/PLAN.md](docs/PLAN.md): current phase, acceptance gates, and next issue.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): ownership and deployment boundaries.
- [docs/decisions/0001-factory-boundaries.md](docs/decisions/0001-factory-boundaries.md): provisional technology choices and open decisions.
- [CONTRIBUTING.md](CONTRIBUTING.md): delivery and verification workflow.

## Current scope

Phase 0 prepares a fresh repository, architectural diagrams, a phased plan, and Linear tracking. Phase 1 evaluates pinned upstream Symphony; runtime implementation has not started. Do not interpret roadmap phases or diagram nodes as implemented features or authorization to begin all phases.

## Engineering rules

- Prefer upstream reuse until evaluation evidence supports a custom implementation.
- Begin with one controller, one harness (Codex), one sandbox repository, and one run at a time.
- The controller owns eligibility, claims, retries, policy, and authoritative run state. A worker owns execution. A harness adapter translates its native protocol.
- The worker is initially a logical execution role on the same evaluation host; do not add a worker microservice or a Go daemon solely to fit a diagram.
- The Go/Charm client is optional and must not duplicate controller scheduling or policy decisions.
- Introduce gRPC only at a real network boundary and compare it with the simpler baseline. Transport reconnection does not prove task recovery or exactly-once execution.
- Git workspaces isolate branches; they do not provide a security boundary. Run evaluation inside the selected disposable Linux environment and document its trust boundary.
- Keep runtime state, credentials, and agent workspaces out of Git. Do not copy local Codex authentication files into images or commit literal tokens.
- Preserve traceable run/attempt identities and idempotent external actions when implementing recovery.

## Delivery rules

- Work from the Linear issue's branch. Concurrent agents use isolated worktrees. Do not delegate unless requested or otherwise authorized by applicable instructions.
- Commit with `<type>: <description>` using the types listed in CONTRIBUTING.
- Confirm before pushing, force-pushing, or destructive Git operations. Review and required CI precede merge; automatic merging needs a separate explicit policy decision and authorization.
- Keep README, CONTRIBUTING, AGENTS, plan gates, and decision records consistent.
- Verify before claiming completion. Distinguish local checks from CI, parse checks from visual diagram review, and planned behavior from observed behavior.
- If a required tool or team cycle is unavailable, finish independent work and record the exact gap without fabricating success.
