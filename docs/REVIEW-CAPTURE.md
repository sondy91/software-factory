# Review capture

Capture is separate from the review loop. Capture tooling produces a
manifest; the independent reviewer consumes it. Capture never approves,
merges, or posts to Linear on its own. This file records tool choice,
limits, and reproducible commands. The manifest logic lives in
[`scripts/capture-evidence.mjs`](../scripts/capture-evidence.mjs) and is
covered by `scripts/capture-evidence.test.mjs` (run via `npm test`).

## Tool choice

| Change                    | Driver                                                                                               | Why                                                                                                               |
| ------------------------- | ---------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| Browser UI                | Playwright test with video recording, deterministic fixture data                                     | Drives a real workflow in a real browser and asserts the outcome; a staged animation is never execution evidence. |
| Terminal / CLI            | Charm VHS (`.tape` script) against a real CLI session                                                | Replays typed input into the real binary and records the visible result.                                          |
| Captions or trimming only | HyperFrames, after capture                                                                           | Post-processing only. It never replaces execution evidence.                                                       |
| Nonvisual                 | Failing-then-passing regression test, sanitized request/response, or dry run with before/after state | Compact proof; state what it establishes and what remains untested.                                               |

Dependencies are deliberately not added to the default `npm run qa` gate:
Playwright and VHS are opt-in capture drivers installed on the capture
machine, not controller dependencies. The manifest validator itself is
dependency-free Node.

## Reproducible commands

Browser (fixture data only, isolated profile, no personal windows):

```sh
npx playwright test capture/inbox.spec.ts --reporter=list
# records WebM under the capture directory; the spec asserts the expected row count
```

Terminal:

```sh
vhs capture/factory-status.tape   # writes capture/factory-status.gif
```

Validate a manifest against the exact candidate head, then plan publishing:

```sh
node scripts/capture-evidence.mjs validate capture/manifest.json --head <40-hex-sha>
node scripts/capture-evidence.mjs plan capture/manifest.json
```

## Manifest rules

Every entry ties an artifact to: acceptance criterion, run, exact revision
(full 40-hex SHA), command, fixture, capture time, result, and text
alternative (`alt_text`). Browser entries also carry `before`/`after` when
helpful and are checked for a playable WebM, MP4, or GIF container whose
bytes match the recorded size and SHA-256. Entries over 10 MiB, or a total
over 25 MiB, are rejected; published artifacts are retained for 30 days.

A manifest entry whose revision differs from the current head is **stale**:
replace it with a fresh capture before review. A failed capture is held,
never published, until it has equivalent verified proof or an explicit
operator `disposition`.

## Isolation, publishing, and access

Capture in an isolated fixture session: synthetic fixture data, a fresh
browser profile, and a fixture `HOME` for terminal sessions. No personal
data, credentials, or unrelated windows. Media stays out of Git (see
`/artifacts/` and `capture/` in `.gitignore`); only reviewed artifacts are
published, and only through the controller. Publishing is idempotent by
`sha256:revision:criterion` — a retry after an upload or comment returns
`skip` instead of duplicating either. Embed or link the artifact in Linear
with the `alt_text` as the text alternative, then verify the link opens
without a GitHub login (for example, an unauthenticated request returns a
success status).

## Demonstrated cases

`scripts/capture-evidence.test.mjs` demonstrates: browser playback with a
before/after pair, a terminal case, a nonvisual failing-then-passing case,
a failed capture held for disposition, a stale revision, and a retry that
produces no duplicate upload or comment. It does not prove a live Playwright
or VHS run; those require the opt-in drivers above on a capture machine.
