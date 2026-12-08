# Rich response

`LiveforgeWeb.RichResponseComponents.rich_response/1` accepts `id`, `text`, `status` (`streaming`, `complete`, or `failed`) and `format` (`markdown` or `plain`). The caller owns stream updates and status announcements. Import `assets/styles/rich-response.css` in the application stylesheet.

Markdown is parsed by the vendored MDEx Native Comrak parser with time and memory budgets. It is converted into a bounded allowlist before rendering through escaped HEEx. Only `/factory`, `/workbench`, `/sessions`, `/sessions/sf-142`, and `/gallery` are active links; all other links are inert. Images are omitted and HTML is displayed as text. Unsupported or excessively complex input falls back to bounded plain text with a notice. Input is capped at 16,384 bytes, 400 nodes, 12 levels and eight code blocks. Streaming input uses normal CommonMark parsing, including unfinished fences. Code blocks use the existing CodeBlock component and its existing hook.

MDEx and MDEx Native are vendored dependencies under the MIT license; see `vendor/mdex/LICENSE.md` and `vendor/mdex_native/LICENSE.md` for their notices. This component is original project code.

The native parser budget is cooperative and does not cover Elixir AST conversion or syntax highlighting; it is not a hard end-to-end deadline. The shared code renderer now handles incomplete lexer tokens with a faithful plain fallback. The locked underlying Comrak parser has a BSD-2-Clause notice retained in third_party/comrak; the binding package MIT notice is not a blanket license for Rust transitives. See RICH-STREAMING.md for integration evidence and remaining browser limits.
