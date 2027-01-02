# Quest operator runbook

## Recording a quest

The operator attaches a quest spec to the selected run with
`factory quest AS-123 --spec PATH`. The JSON spec identifies the issue,
criteria revision and required criteria, policy version, repository, PR,
base ref, candidate SHA, and required checks. Its `issue_id` must match the
run. See [the recording implementation](../scripts/factory_quest_record.exs)
for the spec fields.

After reviewing the evidence, the human operator records each criterion with
`factory quest AS-123 accept CRITERION --operator ID` and candidate review
with `factory quest AS-123 review --operator ID`. Use an explicit operator
identity; workers cannot record these decisions. Run `factory quest AS-123 sync`
to collect check, review, and merge evidence through the authenticated GitHub
adapter. The command reports the quest status and missing evidence. A merge
alone does not establish human acceptance. Repeating the same acceptance is a
duplicate, not a new decision. For corrections, the operator can record
`reopen` or `revert` with `--operator ID`.

## Verify in the Phoenix console

Start the console as described in [Local console](../console/README.md), with
`FACTORY_CONSOLE_RUN_ROOTS` set to the absolute path of the selected run directory
or its parent containing immediate run directories. Multiple roots are
comma-separated. For example, from `console/`:

```sh
FACTORY_CONSOLE_RUN_ROOTS="$HOME/Library/Application Support/SoftwareFactory/queue/runs" mix phx.server
```

Open <http://127.0.0.1:4000/guild>. The quest view reads the
controller-owned `run-state.json` from the configured roots and displays the
last quest-bearing run found in root order and sorted directory order. To
verify a particular quest, configure its run directory directly and check the
issue and run ID. The real-run section shows run status, worker identity,
quest state, attempt assignments, missing trusted evidence, and evidence
provenance. Runs without a usable quest are skipped; unsafe or unreadable roots
are reported. With no usable real run, the view shows fixture or historical
trace content instead; do not mistake it for the selected run.

The console is read-only and never records evidence itself. Record decisions
and sync evidence through the operator commands above, then reload the view.
The displayed projection does not replace human review, approval, or merge
policy.
