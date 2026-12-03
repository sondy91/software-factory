# Message actions review — v0.14

Independent Sol review of the Terra implementation and root integration fixes. Final reviewed state: no outstanding actionable findings in the scoped implementation.

## Findings resolved during review

| Finding | Resolution verified |
| --- | --- |
| A previously issued replacement confirmation could apply after Keep and preparing the same message again. | Opening a replacement proposal and keeping a draft now advance `source_revision`. The regression confirms that old consent cannot replace the new proposal. |
| The gallery long specimen copied synthetic text while follow-up preparation resolved different canonical text. | The long specimen installs the same server-owned text in the observation snapshot before projection. Copy and preparation now share the displayed source. |
| Gallery Inspect updated selection without rendering an inspector. | The specimen now renders its selected event inspector. A rendering regression verifies the visible inspector. |
| The single-message gallery specimen accepted IDs belonging to other messages in its full fixture snapshot. | Catalog handling now restricts message actions and replacement decisions to the displayed fixture ID, rejects empty/unavailable specimens, and rejects unexposed observation event families. |
| A very large combining-mark grapheme could exceed the prompt byte limit despite the 900-grapheme excerpt limit. | The excerpt is first capped to a valid UTF-8 prefix of 3000 bytes, then to 900 graphemes. The combining-mark regression verifies a valid bounded draft. |

## Coverage

Reviewed `MessageActions`, `FollowupDraft`, `MessageActionComponents`, clipboard hook, CSS, observation/catalog integration, conversation action slot, prompt hidden context/version fields and reference payloads, and asset registration/load order.

The host resolves canonical visible message IDs and rejects stale context or source revisions. Draft replacement preserves current content until explicit consent. Mutation paths enforce connected/read-only policy. Local receipts retain bounded source scope and bounded prompt/reference data, with at most five receipts. No retry, fork, provider, or harness operation is introduced.

Copy uses the normalized manual-copy textarea and native clipboard API. Generation checks suppress stale asynchronous feedback after another click, update, or destruction; timers and listeners are cleaned up. The toolbar uses native buttons in a sibling group outside message selection buttons. Text and receipt rendering remain escaped. Deferred root scripts register clipboard hooks before LiveSocket construction; the Storybook bundle preserves the same registration order. No dependencies were added; implementation uses the existing MIT/free Petal setup.

## Verification and limits

- Focused ExUnit run: `mix test test/followup_draft_test.exs test/message_actions_test.exs test/liveforge_web/message_followup_test.exs` — **13 tests, 0 failures**.
- `node scripts/message-clipboard-check.cjs` — **passed**, including success, denied/unavailable clipboard, overlapping requests, update invalidation, destruction, and cleanup.
- Existing dependency warnings from MDEx and optional Petal QR support were emitted; neither caused a test failure.
- No browser or alternative UI surface was used. Native browser clipboard permission behavior, visual appearance, and actual keyboard/screen-reader interaction were not exercised by this review. Clipboard evidence is a JavaScript stub check; rendering evidence is server/component output. The full-suite result is owned by the root integration run.

Only this review document was written by the reviewer; source fixes were made by root.
