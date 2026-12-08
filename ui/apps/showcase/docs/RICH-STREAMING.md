# Rich response and streaming rendering — v0.15.0

The new rich response component renders formatted answers in the gallery, native Storybook and streaming response demonstration. Inventory: **45 component prototypes, 5 compositions, 50 registry entries and 52 native stories/examples**. No entry is production-ready.

## What changed

The renderer supports paragraphs, bounded heading levels, emphasis, inline code, lists, blockquotes, rules and fenced code. It reuses the already-installed MDEx Native Comrak parser and existing HEEx code block; no Markdown parser was reimplemented and no browser rendering runtime was added. Raw HTML is shown as escaped text, images are omitted, and only a small exact local-route allowlist produces active links. Other links remain inert text. This is an intentional Markdown subset, not full GFM support.

The streaming response now shows the formatted preview by default and exposes its source through a native Source text disclosure. `format="plain"` retains literal markers. The four-fragment simulator includes an open code fence followed by its body and closing fence; it retains the existing sequence, byte, timer invalidation, PubSub and snapshot recovery contracts. The accumulator still stores plain UTF-8 text; formatting does not change provider/transport state or introduce a real model connection.

Inputs are capped at 16,384 UTF-8 bytes. Conversion is limited to 400 nodes, 12 levels and eight code blocks. Unknown or excessive structures fall back to the bounded escaped original text with a notice. Invalid UTF-8 is omitted after the valid prefix and explicitly reported. The native parser receives cooperative 100 ms/8 MiB budgets. AST conversion and syntax highlighting run outside that native budget, so it is not a hard end-to-end rendering deadline. Production throughput still needs measurement under realistic concurrency.

See RICH-RESPONSE.md for attributes, format/status contracts, exact routes and reuse requirements. The caller supplies a unique valid component ID and owns stream/status updates. Code IDs derive from that ID and fence ordinal, so multiple response instances remain independent.

## Shared code and clipboard fixes

Independent review found that the existing Elixir lexer could emit bare byte/diagnostic values for unfinished strings or sigils; the code renderer could crash when a partial stream reached it. The shared code path now normalizes lexer values, verifies that the tokens reproduce the source, and falls back to plain escaped code when tokenization cannot do so. Reversed accumulation avoids repeatedly appending to long token rows.

Code-copy feedback now uses a generation guard so asynchronous completion after a patch, destruction or newer request cannot report stale success. An already-started browser clipboard write cannot be cancelled by that guard. Source textareas and preformatted plain/source output include an LF sentinel to account for HTML's initial-newline parsing behavior and preserve a real leading blank line. This also fixes manual-copy text in message actions.

These changes improve the prototype's existing code primitive; the renderer does not claim to execute code or create a terminal session.

## Review and evidence

Terra implemented the rich renderer and focused tests; root integrated streaming, shared primitive fixes and lifecycle checks; Sol independently reviewed and re-reviewed both concrete findings. See RICH-RESPONSE-REVIEW.md.

- **180 server tests, 0 failures**: all catalog/native stories; Markdown/HTML/URL/image restrictions; text/node/depth/fence limits; Unicode/source preservation; incomplete Elixir strings/sigils/heredocs; every simulator prefix; code ID uniqueness; plain mode; leading-LF sentinel output and empty states.
- **15 new HTTP checks pass** for rich variations, streaming examples, Storybook and built assets. Existing message-action and observation HTTP checks also pass.
- Code-copy streaming lifecycle, message-clipboard and resizable adapter Node checks pass. These are stubs/helper tests, not browser integration results.
- Compiled app/Storybook CSS parses and includes required rich/source-disclosure rules. Supplied browser assertions and built scripts pass syntax checks.
- App CSS: **509,124 raw / 57,844 gzip bytes**. Shared selected-Petal/clipboard bundle remains **65,754 raw / 16,377 gzip bytes**. App hooks: **3,917 raw / 1,200 gzip bytes**. No browser latency or rendering performance benchmark was run.
- Offline preview contains **233 actual Phoenix-rendered routes/variations**. Backend, clipboard and resize controls are disabled; native source disclosure and manual text selection remain available.

Browser access remains unavailable after the prior policy denial, and no alternate browser surface was attempted. No new screenshot, visual-regression, keyboard/focus/accessibility, native clipboard permission or actual browser reconnect pass is claimed. Leading-newline DOM/clipboard assertions are supplied for a permitted browser; server sentinels and stubs do not replace that verification. Existing MDEx and optional Petal QR warnings remain.

## Licensing

Rendering/conversion and integration are original project MIT code. Existing MDEx and MDEx Native package notices are MIT; their underlying locked Comrak 0.59.0 parser is BSD-2-Clause. The exact crate archive was checked against the existing Cargo.lock SHA-256, its manifest license verified, and its COPYING notice preserved under third_party/comrak with provenance. The notice is also embedded in the offline artifact. No Comrak source or native binary was added to the source ZIP, and no dependency version changed. This improves the component-level record; a complete Rust/transitive SBOM and advisory review remains a public-release gate.

## Next

Run the browser/accessibility suite in a permitted environment, benchmark bounded parsing/highlighting with concurrent streams, and connect a real read-only authorized harness session with durable cursor recovery. Broader tables/citations/diagrams or real retry/fork/steering should follow actual product contracts rather than bypass these readiness checks.
