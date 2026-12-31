# ADR 0011: Style the existing `factory` command; no Go/Charm client yet

Date: 2026-12-31

Status: accepted. Implemented in `scripts/factory_cli.exs`. Applies to the
operator `factory` command only; the controller keeps ownership of all
operations, eligibility, policy, claims, and authoritative state.

## Context

ADR 0001 reserves Go/Charm for an optional client over the controller's
operations, and `factory` was plain Elixir output. A Charm/Bubble Tea front
end would add a second language, a build and release step, and a second
client to keep in sync with every controller operation, for presentation
alone. The command is a standalone `elixir scripts/factory_cli.exs`
invocation with no Mix project or Hex dependencies, so a Charm dependency
could not even be fetched offline.

## Decisions

1. **Style in place.** Keep `factory` as the Elixir CLI in
   `scripts/factory_cli.exs`. Styling is a small ANSI layer
   (`paint/3`, `state_color/1`, `progress_bar/2`, `aligned_table/2`,
   `section_header/2`, `spin/3`) in the spirit of Charm/Lipgloss, with
   no new dependency. A thin Go/Charm client stays gated on a real need
   (for example an interactive TUI), as ADR 0001 already requires.
2. **Colour is opt-in by the terminal, never by data.** Colour is used
   only on a TTY, with `TERM != "dumb"` and `NO_COLOR` unset. Piped
   output and `NO_COLOR` stay byte-for-byte plain. The spinner is
   written to stderr only on a TTY, so piped output is unaffected.
3. **Text labels carry the meaning.** Every state keeps its plain text
   label (`running`, `paused`, `HELD`, `failed`, `ready to publish`,
   `ok`, `WARN`, `FAIL`); colour only reinforces it. `factory status`
   groups Service, Usage, and Delivery; usage values ending in
   `<n>% left` gain a progress bar. `factory runs` and `factory queue`
   render aligned `ISSUE` / `TITLE` / `STATE` tables. Foreground work
   (`factory run`, `factory publish`, delivery waits) shows a spinner
   on a TTY.
4. **No operation moved.** The CLI still only calls the controller's
   existing Elixir modules (`FactoryQueue`, `FactoryDeliver`,
   `FactoryRun`, `FactoryPublish`, ...). Nothing in this decision
   changes dispatch, claims, delivery, or review behaviour.

## Alternatives

| Alternative            | Reason not chosen                                                              |
| ---------------------- | ------------------------------------------------------------------------------ |
| Go/Bubble Tea client   | Second language, build/release, and client sync for presentation alone.        |
| Hex styling dependency | Standalone script has no Mix project; offline evaluation cannot fetch Hex.     |
| Always-on ANSI colour  | Breaks pipes, logs, and `NO_COLOR` consumers; labels alone must stay readable. |

## Consequences

- `npm run qa` and `npm run qa:elixir` still cover the CLI; new tests
  pin `styled?/2`, `progress_bar/2`, `aligned_table/2`, and the
  status sections.
- A future Go/Charm TUI would consume the same controller operations
  over the boundary in ADR 0001 and must not duplicate policy.
