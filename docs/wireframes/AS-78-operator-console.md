# AS-78 operator console wireframe

Status: draft wireframe for review. It records the chosen visual direction
before implementation in AS-79; Austin approves or revises it. It is not a
deployed design and grants no new capability.

## Wireframe

Open the Excalidraw board in Excalidraw (local file, or drag it onto
excalidraw.com):

- [AS-78-operator-console.excalidraw](AS-78-operator-console.excalidraw)

The board contains five panels: (1) desktop inbox plus selected detail,
(2) narrow-width single column, (3) empty, stale and unavailable states,
(4) keyboard and focus flow, and (5) the decisions recorded below. Link
this issue, AS-78, to the hosted copy when the operator publishes the board;
the local file in this repository is the reviewable source until then.

Inputs: the AS-77 plan and
[source notes](../research/operator-console-inspiration.md), and the
synthetic snapshots in `console/lib/factory_console/fixtures.ex`. Copy
below is taken from those fixtures, not invented run data.

## What is shown

### Attention list (default filter: Needs attention)

Priority order follows `FactoryConsole.RunInbox`: decisions, blocked,
failed, review-ready, uncertain, stale, unavailable; running runs appear
only under All runs. Each row shows, at a glance:

- Issue identifier and human status label.
- One short reason line and age since observation.
- No test/CI detail, remedy text, or controls in the list.

Representative rows from the fixtures:

| Fixture   | Status label         | Reason line                                                    |
| --------- | -------------------- | -------------------------------------------------------------- |
| FIXTURE-2 | Blocked              | Missing prerequisite: "The synthetic prerequisite is missing." |
| FIXTURE-3 | Needs decision       | Pending operator decision; read-only in this phase             |
| FIXTURE-5 | Failed               | Test failed                                                    |
| FIXTURE-6 | Needs reconciliation | Outcome uncertain                                              |
| FIXTURE-4 | Ready for PR review  | Tests passed, CI passed, draft PR #42                          |

### Selected run detail

Desktop keeps the list beside the detail, so the operator can move between
runs without losing place. Narrow width replaces the list with the detail
and a sticky Back control. The detail shows:

- Issue, run id, attempt, status label, last known stage, and observation
  time and age.
- Worker problem and proposed remedy as text only (for example, FIXTURE-2:
  "Review the prerequisite before dispatch."). A remedy is a proposal, not
  an approval or a policy change.
- Test and CI evidence and the draft PR reference, labelled as evidence
  from that observation only.
- Linear issue and PR links, opening in a new tab and reachable by keyboard.
- A non-operational decision area (see below).

For FIXTURE-4 the status is **Ready for PR review**, backed by local tests
passed, CI passed, and draft PR #42. Verified completion is reserved for
the outcome evidence defined in AS-108; a passing test plus CI and a draft
PR do not imply it.

## Freshness versus stage

Stage and freshness are two separate labels, always shown together:

- **Stage** is the last known run state (for example, `running`).
- **Freshness** is observation age. An observation older than the caller's
  freshness window (default one hour) is **Stale**, even if it previously
  had passing results; an absent observation is **Unavailable**.

FIXTURE-7 therefore reads "Last known stage: running" and "Stale - last
observed 1 hour ago". FIXTURE-8 reads "No timestamp available" and invents
no age, stage, or result. Stale evidence is never presented as live fact;
the remedy is Refresh, which only re-reads local sources.

## Empty state

The empty inbox says "Nothing needs attention" and explains that no
blocked, failed, uncertain, decision, or review-ready runs appear in this
observation. It does not claim the factory is idle: running runs live
under All runs.

## List versus detail (density decision)

The list is dense and scannable: issue, status, one reason line, and age.
Evidence values, full problem and remedy text, links, and source details
belong only in the detail. This keeps the first screen answerable at a
glance ("what needs me?") without implying that a row's evidence has been
checked. Prominent colour is reserved for blocked, failed, uncertain, and
decision states; review-ready uses a quiet green. Colour is never the sole
signal: every status has a text label.

## Navigation and keyboard flow

- Desktop: select a row to load its detail in the right-hand panel; the
  selected row keeps a visible focus ring.
- Narrow: opening a row replaces the list with the detail; a sticky
  **Back to inbox** control returns, and Esc or Browser Back does the same,
  restoring focus to the row that was opened.
- Keyboard: Tab and Shift+Tab move through filters, rows, links, and Back
  in visual order; Arrow Up and Down move between rows; Enter or Space
  opens the focused row. Focus uses a 3px outline that does not rely on
  colour alone.

## Read-only controls

Decision controls for future phases (Approve, Deny, Request changes)
appear in the detail only as disabled, greyed placeholders with copy
stating they are non-operational in this read-only phase. They are not
buttons that submit, and the console makes no mutation routes. Refresh
re-reads local sources only.

## Contrast

Body text targets at least 4.5:1 and large or bold text at least 3:1
against its background. Status text is dark on light fills; disabled
controls are greyed but still labelled, and their disabled state is
conveyed by the label and lack of focus action, not colour alone. AS-79
must verify these ratios in the implemented theme before review.

## Unresolved decisions

- Exact hosted Excalidraw link and who owns publishing it (operator to
  link; the local file is the source of truth until then).
- Whether the review-ready filter is a first-class tab or only a filter
  chip in AS-79; the wireframe shows it as a filter.
- Wording for "Needs reconciliation" versus the internal `:uncertain`
  status; the wireframe uses the human label.
- Whether run detail eventually shows a timeline, per AS-77; this phase
  shows only the single observation.
- Final palette and type scale, which Austin creates as the visual design.
  This wireframe fixes layout, density, terminology, and state treatment
  only.

## Next step

AS-79 implements the read-only console from this reviewed wireframe using
the fixtures. No decision, dispatch, or external-write behaviour is in
scope for AS-78 or AS-79.
