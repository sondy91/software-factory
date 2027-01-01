# Software Factory

Tag a Linear issue and this Mac turns it into a reviewed pull request. You do the merging. New machine? Start with [setup](docs/SETUP.md). The hands-off path needs [automatic delivery](docs/FACTORY-SERVICE.md#turn-on-automatic-delivery).

## 1. Tag an issue

In the Software Factory project, assign the issue to yourself, set it to **Todo**, and add the `factory-run` label. Give it a short description and a bulleted list of criteria:

```md
Add a glossary page at docs/GLOSSARY.md. Change nothing else.

## Acceptance criteria

- The glossary defines run, claim, and snapshot.
- The glossary is one bullet list under a single heading.
```

The service picks it up within a minute. To check it first, run `factory check AS-123`. To start it yourself, run `factory run AS-123`.

Hosted Codex runs by default, on the [models you choose](docs/SETUP.md#3-add-credentials). Add `model-grok` to run one issue on [Grok](docs/SETUP.md#8-use-grok-optional), or `model-qwen` or `model-muse` to use a local Ollama model. `factory models` lists the choices. If you set a [local fallback](docs/SETUP.md#7-add-local-models-optional), it takes over while cloud usage is exhausted.

## 2. Check on it

```sh
factory status        # what the service is doing
factory decisions     # blocked, parked, or failed runs waiting on you
factory queue         # what runs next, and why other issues wait
factory runs          # recent runs
factory show AS-123   # details and the next step for one run
factory logs AS-123   # what the worker did
factory --version     # executing revision vs. active service release
```

You get a macOS notification when a run finishes, parks, or holds the queue. A parked notification includes the worker's question or problem and the next command; `factory status` and `factory decisions` list every run waiting on you, oldest first.

`factory status` and `factory queue` also report In Progress issues and
unreconciled runs (closed-unmerged PRs with surviving branches, parked or
failed runs with workspaces) instead of only "Nothing is ready to run".

## 3. Handle the outcome

| You see                           | Do this                                                                                                                                                                                 |
| --------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `in review`                       | Read the PR and merge it on GitHub.                                                                                                                                                     |
| `ready to publish`                | `factory publish AS-123` shows the diff, runs checks without the factory delivery settings, prints a short result, and asks before committing, pushing, and starting review and repair. |
| `committed`                       | `factory publish AS-123` picks up where publishing stopped.                                                                                                                             |
| `parked` before a PR exists       | Read `factory show AS-123`. Then `factory publish AS-123` to publish by hand, or `factory retry AS-123`.                                                                                |
| `parked` with a PR                | Fix and merge the PR on GitHub yourself, or close it. If no review ran, `factory publish AS-123` tries again.                                                                           |
| `parked (worker needs input)`     | Read `factory show AS-123`, fix the issue or setup, then `factory retry AS-123`.                                                                                                        |
| `HELD`                            | Read `factory show AS-123` and `factory logs AS-123`. Then `factory release` and, if you want another try, `factory retry AS-123`.                                                      |
| `Hosted deferred until ...`       | Nothing. Codex hit its usage limit and resumes after the reset. Local models keep running.                                                                                              |
| `Grok ... out of usage until ...` | Nothing. Grok reached its cutoff. Without a fallback, Grok work waits for the reset.                                                                                                    |
| `Fallback ... covers ...`         | Nothing. The local fallback runs cloud work until usage resets. If usage is unknown, check the cloud login with `factory doctor`.                                                       |
| Nothing happens                   | `factory check AS-123`, then `factory doctor`.                                                                                                                                          |

`factory retry` works only before a PR exists. After that, open a new issue. If the service is running, a retried issue starts on the next poll.

## 4. Pause

```sh
factory pause    # a run in progress still finishes
factory resume   # unpauses polling, then prints a report-only reconciliation sweep
```

`factory resume` pickup is not the same as reconciling interrupted work:
automatic pickup still dispatches only Todo issues. The sweep classifies
interrupted factory-owned runs as adopt, re-publish, requeue, parked,
retireable, or needs-decision, and starts no worker. Run
`factory adopt AS-123` for an adoptable run: it stays In Progress, re-acquires
the claim, writes a checkpoint (acceptance criteria, base SHA, git status and
diff, last outcome, local commits) in the preserved `queue/runs` workspace,
and starts a new worker there, routing model and fallback exactly like a
fresh dispatch. A closed-PR run with a surviving `factory-eval/<uuid>`
branch is re-published from the recorded commit without a fresh worker.
Live, dirty-against-a-moved-main, or delivery-started runs need an operator
decision; the sweep never auto-rebases a dirty tree.

## Good to know

- The repository is public. The commit title comes from the issue title, and the worker can put issue content in its changes.
- With automatic delivery, changes to CI, hooks, dependencies, `AGENTS.md`, `eval/`, and `scripts/` wait for you to publish them.
- With automatic delivery, the factory [repairs review findings](docs/INDEPENDENT-REVIEW.md#automatic-repair) for up to three review rounds. Leftover findings go to a new Backlog issue for you to schedule.
- Automatic delivery stops picking up work while three factory PRs are open.
- Avoid merging into `main` while a run is in flight. The factory stops delivering a run once its base moves.
- A Grok worker is less confined than a Codex worker. See its [measured exposure](docs/decisions/0009-grok-adapter.md#measured-exposure).
- Container dispatch is disabled. See the [containment evidence](docs/evidence/AS-136-container-containment.md).
- `factory help` lists every command.

## More

[Setup](docs/SETUP.md) · [Service](docs/FACTORY-SERVICE.md) · [Independent review](docs/INDEPENDENT-REVIEW.md) · [Delivery policy](docs/decisions/0007-unattended-delivery.md) · [Plan](docs/PLAN.md) · [Architecture](docs/ARCHITECTURE.md) · [Contributing](CONTRIBUTING.md) · [Use another repo](docs/RETARGETING.md) · [Evaluation reference](docs/AS-56-PREFLIGHT.md)

Licensed under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) for upstream attribution.
