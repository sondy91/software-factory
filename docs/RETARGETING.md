# Use another repository or Linear project

The factory is built for one operator, one Linear project, and one GitHub repository. These values are constants in the code, so forking alone does not retarget it. Find every occurrence:

```sh
git grep -nE 'sondy91|austins-personal-workspace|5d1cde63|eb5a33c5|55b59153|e5edc669c648|MDQ6VXNlcjY0MTI3MzM|AS-\[|Repository quality|quality\.yml' -- scripts eval
```

| What                                  | Where                                                                                                                                                                              |
| ------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Linear project, team, and owner IDs   | `scripts/factory-preflight.mjs`, `scripts/factory_cleanup.exs`, `eval/WORKFLOW.md`, `eval/symphony-single-issue.patch`                                                             |
| GitHub repository and owner           | `scripts/factory_queue.exs`, `factory_run.exs`, `factory_service.exs`, `factory_cleanup.exs`, `factory_cli.exs`, `factory-preflight.mjs`, `review-loop.mjs`, `review-followup.mjs` |
| Linear workspace URL                  | `scripts/factory_queue.exs`, `factory_run.exs`, `publish_factory_result.exs`, `factory-preflight.mjs`, `prepare-factory-handoff.mjs`, `review-followup.mjs`                        |
| Issue prefix `AS-`                    | Every script that validates an issue identifier                                                                                                                                    |
| GitHub account allowed to merge alone | `verifyCleanup` in `scripts/factory-preflight.mjs`                                                                                                                                 |
| Required CI check and workflow        | `scripts/publish_factory_result.exs`, `factory_service.exs`, `factory-preflight.mjs`, `review-loop.mjs`                                                                            |
| LaunchAgent label                     | `scripts/factory_cli.exs` and your plist                                                                                                                                           |

The Linear project slug is the part of the project URL after the name. Look up the other IDs through `https://api.linear.app/graphql`. Create a `factory-run` label in the team, and keep the statuses Todo, In Progress, In Review, Done, Canceled, and Duplicate.

The tests embed the same values. Update them with the constants, reapply the edited patch to the Symphony checkout, and run `npm test` and `npm run qa:elixir`.

Before enabling automatic delivery on another repository, extend the protected paths in `scripts/delivery-screen.mjs` and confirm its CI uses a read-only token and no secrets.
