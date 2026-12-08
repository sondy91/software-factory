# Darkhold themes, brand and entry components — v0.16.0

The reference visuals now inform selectable palettes and reusable entry-screen building blocks. **Neutral remains the default**. The login preview is at `/login`, reachable from Factory and the component catalog. Inventory: **51 component prototypes, 6 composed screens, 57 registry entries and 59 native stories/examples**. Six newly cataloged components expose both new branding and already-used Petal primitives; these are not six entirely new interaction engines.

## Palette picker

| Palette | Key | Treatment |
| --- | --- | --- |
| Neutral | neutral | Existing restrained black/white default |
| Mint | mint | Existing mint preference preserved |
| Void Violet | violet | Existing violet key preserved |
| Crimson Iron | crimson | Obsidian/charcoal, deep crimson solid buttons, silver text, brighter readable focus/text accent |
| Glacier | glacier | Cool blue-black surfaces with cyan accents |
| Emerald | emerald | Dark green surfaces and emerald accents |
| Eclipse | eclipse | Magenta/fuchsia accents over dark violet-black surfaces |
| Slate & Silver | silver | Silver primary treatment with a blue secondary accent |

All eight choices appear in the same reusable picker across operations, factory, gallery, sessions, observation, workbench and login. New palettes have light/dark token values. `--brand` is reserved for decorative marks; readable accent text uses `--accent`. Crimson's `--primary`/`--primary-ink` solid-button pair is separate from readable focus tokens. Body, muted and accent text on declared surfaces and primary foreground/background pairs are checked numerically; this is not a full accessibility certification.

The browser normalizes stored accent values, handles denied storage, synchronizes multiple pickers in one host, and restores selection after patches. Existing preference keys are retained. Native Storybook canvas selectors are rewritten to `:scope`, and base light tokens stay in the earlier CSS layer so explicit palette overrides win. Computed browser appearance remains unverified.

## Reusable components

| Component | Implementation and composition |
| --- | --- |
| Theme picker | Shared registry of eight choices; native labeled select and small local hook |
| Brand logo | Original inline SVG monogram and sigil, mark/lockup, three sizes and decorative/named modes |
| Loading indicator | Existing Petal spinner, accessible text, brand option and reduced-motion rules |
| Form field | Existing Petal input for text/email/password, associated label, help/error IDs and forwarded native attributes |
| Button | Thin shared Petal wrapper for primary/outline/ghost/danger, busy/disabled state and caller slots/events |
| Login form preview | Composes the shared logo, fields and buttons; default/error/loading/SSO-only/disabled examples |
| Login screen | Responsive two-column entry composition, original CSS/SVG fortress motif and theme picker |

The brand monogram and sigil are original vector interpretations of the supplied direction, not exact conversions of the textured raster marks. No supplied mockup, character artwork, image crop or external font is embedded. This keeps the building blocks lightweight, recolorable and clear to redistribute with the prototype's existing license. The library itself retains its Liveforge working name; Darkhold is the example application brand.

General field/button primitives are reusable in real application forms. The login preview deliberately uses fixed read-only samples outside an HTML form: its buttons send only action and context metadata. No credentials are submitted, retained, authenticated or forwarded. A 500 ms local simulation shows loading followed by a clear no-authentication-service notice; it never creates a session or redirects. SSO-only mode hides credential controls and rejects their event; unavailable controls are also rejected by the state owner. Real authentication, password recovery and identity-provider integration remain separate work.

See `THEMES.md`, `BRAND-COMPONENTS.md` and `LOGIN.md` for APIs and state ownership. Native component stories are static fixtures; gallery and composed examples wire the preview events. Loading fixtures may intentionally remain static for inspection.

## Evidence and review

Terra implemented the theme, brand and login modules; root integrated them; Sol independently reviewed and verified fixes. Review caught missing Petal token scope and low-contrast crimson eyebrow text. Components now self-scope the Petal bridge, and small text uses the tested accent token. See `DARKHOLD-REVIEW.md`.

- **195 server tests, 0 failures**: all catalog variations and native stories; labels/help/errors and loading semantics; unique IDs; every picker option on seven application shells; attribute forwarding; sample-only login rendering; timer completion and stale-context rejection; inactive gallery and SSO/disabled policy.
- **27 new HTTP checks pass**, plus prior rich-response and observation route checks. Evidence is in `evidence/darkhold-http-smoke.txt`.
- **Theme Node checks pass** for invalid preferences, storage denial, multiple pickers, patch recovery and declared new-palette contrast pairs. Existing clipboard/code-copy/resize helper checks also pass.
- App/Storybook CSS parses, contains the new component/palette rules, and keeps default light tokens in the earlier layer. Supplied browser assertions are syntax-checked only.
- App CSS: **516,490 raw / 59,617 gzip bytes**. Shared browser bundle: **67,278 raw / 16,817 gzip bytes**; app hooks **3,613 raw / 1,161 gzip bytes**. No runtime package was added.
- Offline preview opens on the login screen; its Catalog link opens the library. It contains **263 actual Phoenix-rendered routes/variations**, including the full login page. Palette, light/dark, navigation and native disclosures work as local appearance helpers; server actions remain disabled.

Browser access remains unavailable after the earlier policy denial; no alternate browser surface was attempted. There are no new screenshots or successful computed-style, mobile overflow, keyboard/screen-reader, reduced-motion or real reconnect checks. Source/helper tests do not establish those outcomes. Existing MDEx and optional Petal QR compile warnings remain.

## Licensing and next work

Original theme, vector mark, CSS and preview code use the existing project MIT license. Inputs, buttons and spinner reuse the already-vendored public Petal Components MIT package. No paid Petal source, proprietary AI Canvas source, image/font asset, new dependency or React runtime was introduced. Existing notices are retained.

Next priorities are browser/visual/accessibility verification, actual authentication and SSO integration in the consuming application, and real authorized harness/session data. A preview of a login is not an authentication boundary.
