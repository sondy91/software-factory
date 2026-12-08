# Rich response v0.15 independent review

Reviewed `Liveforge.RichResponse`, HEEx rich response rendering, shared code block rendering/tokenization, clipboard hook, and targeted tests. Review used source inspection, ExUnit, and a Node lifecycle stub. No browser automation was used.

## Findings

1. **High: incomplete Elixir syntax can crash response rendering.** `Liveforge.Code.lines/2` assumes every Makeup token value is iodata. For streaming fenced content `"```elixir\n\""` and `"```elixir\n~r/["`, parsing succeeds, but token rendering raises `ArgumentError` at `IO.iodata_to_binary/1`. The parser rescue cannot catch a later rendering exception. Shared code tokenization should safely fall back to escaped original text and have component-level regression coverage for unfinished strings and sigils.

2. **Medium: a leading blank code line is lost by initial HTML parsing of clipboard source.** Input `"```text\n\nhello\n```"` produces code literal `"\nhello\n"`. The shared code block places that literal immediately after an opening textarea tag. HTML parsing discards the first LF after `<textarea>`, so the initial DOM value differs from the code literal. Preserve source through an encoding or attribute that avoids this parsing rule; verify leading LF and streaming updates.

## Other observations

- No raw HTML rendering, image rendering, URL scheme bypass, or direct injection sink found in rich-response conversion/rendering. Dynamic node values use HEEx escaping and active links require exact local route membership.
- Input has a copied 16,384-byte valid UTF-8 prefix. Conversion counts nodes globally, bounds tree depth and code blocks, and returns escaped original bounded text on conversion failure.
- Native parse options correctly supply 100 milliseconds and 8 MiB. Native cancellation is cooperative, and AST conversion occurs after the native parser budget. The input cap provides an additional bound; these settings should not be described as a hard end-to-end render deadline.
- Code IDs are unique per rich-response prefix and fence ordinal. Clipboard generation tracking invalidates pending feedback after updates/destruction and ignores stale overlapping requests.
- HTML blocks become block-level escaped text; inline HTML becomes escaped inline text. CommonMark AST determines inline versus block structure.

## Verification

- `mix test test/rich_response_test.exs test/liveforge_web/review_test.exs`: 12 tests, 0 failures.
- `node scripts/code-copy-check.cjs`: passed.
- Direct streaming lexer probes confirmed unfinished quote and sigil exceptions; incomplete bitstring and a 16,000-character open-parenthesis fixture completed.

Findings above describe the reviewed implementation before remediation. Parent agent is applying fixes and should record post-fix verification separately.

## Remediation re-review

Both findings are resolved in the reviewed source. `Code.safe_tokens/2` normalizes lexer values, verifies exact source reconstruction, and falls back to escaped original text on malformed or incomplete tokens. Line construction now uses reversed accumulation. Shared source textareas prepend an LF sentinel so HTML parsing preserves an actual leading source LF; plain/source preformatted output applies the same HTML parsing correction.

Re-ran `mix test test/rich_response_test.exs test/liveforge_web/review_test.exs test/liveforge_web/rich_streaming_test.exs`: **16 tests, 0 failures**. This includes incomplete string, sigil and heredoc rendering, all four demo prefixes, source fidelity, duplicate-ID checks, leading-LF sentinel output and explicit plain mode. Re-ran `node scripts/code-copy-check.cjs`: **passed**.

No remaining blocking findings from this review. Browser clipboard/DOM assertions remain authored but unexecuted; native browser behavior was not independently exercised in this environment.
