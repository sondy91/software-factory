# Worker friction review (AS-84)

Review only. This document groups friction signals, classifies suggested
remedies, and records what is unmeasured. It implements no remedy, grants no
access, and changes no policy. Every suggested change below needs Austin's
separate approval before any work starts.

Reviewed against base `ea21d0a16896054fb64acd50a1fcd9b65a61bfcd`. The
private run directories that hold `operator-review.json` records live outside
this workspace, so no retained worker-report corpus was available to count.

## Scope refinement

The issue as written assumed operator run evidence and decision history were
already reliable enough to group recurring worker-reported problems. In this
workspace that precondition is not met:

- No private `operator-review.json`, worker proposal, or access-request
  corpus is committed or present; worker files are kept out of Git by design
  (see [Worker proposals for Austin's review](AS-56-PREFLIGHT.md#worker-proposals-for-austins-review)).
- A single-turn evaluation had no access to private run directories or to
  Linear, so no new run evidence could be collected for this review.

### Issue record for AS-84

The following is the refined scope recorded for AS-84. It is the canonical
text for the issue's scope note; any issue copy should match it verbatim
apart from surrounding issue formatting.

- **Corroboration requirement:** group only friction patterns corroborated
  by at least two committed sources (decision records, code, tests, or
  sanitized evidence notes).
- **Structural-risk separation:** label structural risks separately from
  observed reports.
- **Frequency status:** record frequency as **unmeasured** until a retained,
  sanitized proposal corpus exists.

Single anecdotes and future-phase ideas are excluded. Nothing in this
refinement authorizes a fix, grants access, or changes policy.

## Method

Sources searched: `git log` for mitigation commits, `docs/decisions/`,
`docs/evidence/`, the proposal/access intake in `scripts/factory_run.exs`,
`scripts/worker_access.exs`, and `scripts/worker_continuation.exs`, and the
Hex intake in `scripts/factory_hex_intake.exs` with
[Hex dependency intake](HEX-DEPENDENCY-INTAKE.md). A pattern is listed only
when a mitigation, gate, or test already acknowledges it; that proves the
friction was anticipated or seen once, not that it recurs at a known rate.

## How to tell tooling fixes from policy changes

Apply this test to any remedy, including ones not listed here:

- **Tooling fix:** changes code, configuration, prompts, staging, or
  read-only reporting while leaving eligibility, approval, sandbox,
  network, credential, usage, repair, and merge authority exactly as the
  current ADRs state. Example: surfacing the exact missing permission in a
  worker report, or re-staging a Hex bundle before a run starts.
- **Policy change:** changes who may do what, how much, or under whose
  approval — dispatch eligibility, sandbox or network reach, credential
  exposure, usage cutoffs, repair rounds, CI-repair authority, protected
  paths, diff caps, fallback defaults, retention, or merging. Example:
  granting `/tmp` to Grok, raising the repair-round cap, or auto-repairing
  CI failures.
- **Borderline:** a threshold or protected-path change is policy even when
  it is one constant in code, because it decides what a gate holds. A
  read-only aggregator over existing `operator-review.json` records is
  tooling; deciding where they are archived and how long they are kept is
  policy.

A worker proposal, a worker report, or this document never grants access or
changes policy. Access requests stay operator decisions under
[ADR 0002](decisions/0002-agent-authorization.md) and
[ADR 0012](decisions/0012-operator-approval-isolation.md); proposals are
preserved non-executably for Austin's review.

## Grouped findings

### WF-1 — Sandbox and access-request round trips

- **Impact:** a run stops instead of finishing; in a single-turn evaluation
  it cannot resume at all, so the operator must decide and re-dispatch.
  Known triggers include a Hex bundle that is not staged, a Phoenix test
  that needs a localhost listener, Mix's concurrency-lock socket, and
  Grok's refusal of file-tool edits without `/tmp`.
- **Evidence:** [Hex dependency intake](HEX-DEPENDENCY-INTAKE.md) records
  the 24-hour receipt, per-run bundle copies, `MIX_OS_CONCURRENCY_LOCK=0`,
  and the separate listener permission; [ADR 0009](decisions/0009-grok-adapter.md)
  decisions 6–7 and 14 record the narrow Grok sandbox, shell-only edits,
  and Codex-only continuation and Hex bundles; `scripts/worker_access.exs`
  and `scripts/worker_continuation.exs` plus their tests implement the
  request/continuation path.
- **Tooling remedy (needs approval to build):** preflight checklist that
  names, per project and harness, the permissions a run needs before the
  worker starts, and a report template that states the exact missing
  permission instead of a generic blocker.
- **Policy proposal (Austin only):** widening any read, network, listener,
  or `/tmp` grant, or making continuation and Hex bundles available to
  Grok. Do not grant these from a proposal.
- **Repeat-friction reduction:** unmeasured. No denominator of runs or
  access requests exists in this workspace.

### WF-2 — Offline Hex intake freshness and version split

- **Impact:** a correct lockfile can still block a run when the receipt has
  aged out (24 hours), the lock changed mid-run, or the wrong Elixir
  version is used for staging (1.19.5) versus offline compile and tests
  (1.20.5). One dependency install per workspace also serializes retries.
- **Evidence:** [Hex dependency intake](HEX-DEPENDENCY-INTAKE.md) states
  the receipt age, new-intake-on-lock-change, one-install rule, and
  version split; `scripts/factory_hex_intake.exs` and its tests enforce
  digest, receipt, and checksum checks; commit `fb935cc` added the staging
  path because workers previously could not install offline.
- **Tooling remedy (needs approval to build):** coordinator check that
  reports receipt age and lock digest before dispatch, so a stale intake
  fails fast with a re-stage command instead of surfacing mid-run.
- **Policy proposal (Austin only):** changing the seven-day release
  cooldown from audit to enforce, or relaxing receipt, checksum, or
  retirement checks. Those are intake policy, not convenience settings.
- **Repeat-friction reduction:** unmeasured.

### WF-3 — Review, repair, and CI-failure parking

- **Impact:** after three review rounds (at most two repairs) remaining
  findings become a Backlog follow-up; a failed CI run parks without a
  repair attempt, and repeated disagreement needs an operator decision.
  Worker effort is bounded, but every exhaustion still costs operator
  triage.
- **Evidence:** [ADR 0010](decisions/0010-automatic-repair.md) sets the
  round cap, parks on failed CI and on access requests, and creates one
  follow-up issue; `scripts/review-loop.test.mjs` covers repeated
  disagreement requiring fresh evidence.
- **Tooling remedy (needs approval to build):** carry the grouped
  remaining findings, with the round that produced each, into the
  follow-up issue body, so triage does not need the private run record.
- **Policy proposal (Austin only):** raising the round cap or
  auto-repairing CI failures. Both change delivery authority and need
  evidence from counted runs first.
- **Repeat-friction reduction:** unmeasured. The cap is a policy bound,
  not a measured failure rate.

### WF-4 — Usage-limit deferrals and fallback uncertainty

- **Impact:** an unknown, incomplete, or stale usage reading moves an
  attempt to the local fallback or waits; two unreadable Grok readings
  stop a run. When the fallback is off (the default), exhausted cloud
  work waits for the reset instead of progressing.
- **Evidence:** [ADR 0008](decisions/0008-local-fallback.md) decisions 1–3
  and 6 set the controller-owned switch, cutoffs, and clean-restart rule;
  [ADR 0009](decisions/0009-grok-adapter.md) decision 10 records Grok's
  80% cutoff and polling; `scripts/factory_queue.exs` and
  `scripts/usage-read.mjs` implement the checks.
- **Tooling remedy (needs approval to build):** record the reading's age
  and cutoff that caused each deferral in the run record, so `factory
queue` can say why an issue waits without guessing.
- **Policy proposal (Austin only):** changing the 90% Codex or 80% Grok
  cutoffs, enabling the fallback by default, or allowing a second automatic
  model switch. The controller decides model switches; workers never do.
- **Repeat-friction reduction:** unmeasured.

### WF-5 — Screening and protected-path holds

- **Impact:** unattended delivery parks when a diff exceeds 256 KB, 20
  files, or 2,000 lines, or touches CI, hooks, dependencies, agent
  instructions, `eval/`, quality configuration, or gate-deciding scripts.
  The worker's change is often sound; the cost is a manual `factory
publish` round trip.
- **Evidence:** [ADR 0007](decisions/0007-unattended-delivery.md) states
  the screening limits and protected paths; commit `1e107bb` already
  narrowed the screen gate and raised the diff cap after runs were parked,
  which is evidence of prior friction and of the risk of relaxing blindly.
- **Tooling remedy (needs approval to build):** a preflight estimate of
  file count and diff size, with a prompt hint to split oversized work
  before the worker starts.
- **Policy proposal (Austin only):** changing any cap or the protected-path
  list. One prior narrowing does not justify another without counted
  hold data.
- **Repeat-friction reduction:** unmeasured.

### WF-6 — Proposal and evidence collection gap (enables all measurement)

- **Impact:** this review cannot count recurrence. Proposals are preserved
  only in a private, immutable `operator-review.json` beside the run
  record; there is no central archive or expiry, a missing proposals file
  is recorded as "not supplied" rather than as absence of friction, and
  legacy `improvement` text is kept without a guessed category.
- **Evidence:** [Worker proposals for Austin's review](AS-56-PREFLIGHT.md#worker-proposals-for-austins-review)
  states the non-executable collection, validation limits, and no-archive
  position; `scripts/factory_run.exs` implements the classification and
  the "Austin reviews evidence and decides any separate action" authority
  string; `scripts/factory_cleanup.exs` preserves proposals only while a
  run record is retained.
- **Tooling remedy (needs approval to build):** a read-only aggregator
  that reads existing `operator-review.json` records, groups by the WF
  categories above, and prints counts with the run denominator. It writes
  nothing outside its output and executes no proposal.
- **Policy proposal (Austin only):** where a sanitized corpus is archived,
  how long it is retained, and whether a summary is published to
  `docs/evidence/`. Retention and sharing decisions are operator policy.
- **Repeat-friction reduction:** unmeasured by definition until WF-6 is
  resolved; every other group's "unmeasured" status depends on it.

### WF-7 — Grok-specific structural friction (watchlist, not counted)

- **Impact:** Grok workers edit through the shell, cannot use continuation
  or Hex bundles, and run under a measured weaker sandbox: the dedicated
  Grok login and session folders are readable and the internet and
  localhost are reachable. This is a safety and productivity risk, not yet
  a measured frequency.
- **Evidence:** [ADR 0009](decisions/0009-grok-adapter.md) "Measured
  exposure" and "Live runs" record the readable login, reachable network,
  and AS-153's shell-only edit; decision 14 excludes continuation and Hex
  bundles for Grok.
- **Tooling remedy (needs approval to build):** keep shell-edit guidance in
  the Grok prompt and add a fixture proving a shell-only edit passes
  screening.
- **Policy proposal (Austin only):** enabling Grok for unattended
  delivery, granting `/tmp`, or accepting the measured exposure. None is
  implied by listing it here.
- **Repeat-friction reduction:** unmeasured. Keep as watchlist until
  counted Grok runs exist.

## Decision table for Austin

| Group | Kind | Suggested next step                                     | Approval needed                              |
| ----- | ---- | ------------------------------------------------------- | -------------------------------------------- |
| WF-1  | Both | Tooling checklist first; any grant widening is separate | Austin for build and for any grant           |
| WF-2  | Both | Fail-fast receipt-age check; cooldown mode unchanged    | Austin for build and for cooldown change     |
| WF-3  | Both | Richer follow-up body; cap and CI-repair unchanged      | Austin for build and for cap change          |
| WF-4  | Both | Record reading age and cutoff; cutoffs unchanged        | Austin for build and for cutoff change       |
| WF-5  | Both | Preflight size estimate; caps and paths unchanged       | Austin for build and for cap change          |
| WF-6  | Both | Read-only aggregator; archive and retention undecided   | Austin for build and for retention           |
| WF-7  | Both | Shell-edit fixture; Grok exposure unchanged             | Austin for build and for any exposure change |

No row is approved by this document. Picking a tooling remedy does not
approve the paired policy proposal, and vice versa.

## Measuring repeat-friction reduction next

1. Define the window and denominator before changing anything: runs for
   which `operator-review.json` was collected, grouped by WF category.
2. Record the baseline rate per category (runs with at least one proposal
   in the group divided by the denominator). A single run proves nothing.
3. Change one thing, keep the category definitions fixed, and re-measure
   over a comparable window. Report both windows and the denominator; if
   either window lacks a denominator, record the result as unmeasured.
4. Treat "not supplied" as missing data, never as zero friction.
5. Keep the corpus private and sanitized until Austin decides retention
   and sharing; never paste raw logs, credentials, or private prompts.

## Excluded

- Single-run anecdotes with only one committed source.
- Future phases (Linux/Kubernetes dispatch, Go/Charm controls, gRPC,
  additional harnesses) — no observed worker friction justifies them here.
- Any remedy that would auto-grant access, auto-switch models beyond the
  existing fallback rule, auto-repair CI failures, or auto-merge.
- Secrets, raw logs, and private account data, which are excluded from
  proposals and evidence by design.
