# Control and theme polish — 0.5.1

## Changes

- Neutral surfaces and black/white primary controls replace the green default. Light mode uses black buttons; dark mode inverts to white for contrast. Mint and violet remain explicit options. The same tokens are generated into native Storybook styling and the offline catalog.
- Buttons use 14px labels, 20px line height and medium weight. The send button uses a fixed 36px square with an 18px Lucide arrow-up SVG instead of a font glyph. Its accessible name remains “Send message”.
- Native selects retain native keyboard behavior, use a 16px Lucide chevron inset 12px from the right, and reserve 36px right padding. Focus outlines meet the border with zero offset. Forced-colors mode restores the system arrow. Native option popup styling remains browser/OS owned.
- The chat composer keeps a continuous outer border. Focus anywhere inside highlights that entire border; the input has no independent ring. The send button retains a distinct keyboard focus outline.
- Accent preferences use `forge-accent-v2` so the old implicit mint preference cannot mask the new default. This resets the previous accent once; choosing a new accent persists normally. Theme preference is unchanged.

## Icon source and API

Lucide is used by the shadcn/ui default icon configuration. Two SVGs are pinned to upstream commit `55782beff3a0133df79c417eb68f96e8f19e2404`. Source SVGs and full ISC/Feather-derived MIT notices are included in `third_party/lucide/`. There is no new JavaScript dependency.

```heex
<LiveforgeUI.Icons.icon name="arrow-up" />
```

Icons are decorative (`aria-hidden`, `focusable=false`); their parent buttons supply accessible names. The current subset also supports `chevron-down`.

## Validation

The existing server suite passes 26 tests and renders all component variants and 18 native Storybook entries. All 90 rendered catalog/console/session snapshots have been regenerated. JavaScript syntax and CSS parsing are checked. Browser assertions were added for neutral themes, button sizing, select padding/focus and the composer/icon structure.

Browser execution remains blocked: Chromium fails creating a Unix-domain socket with `Operation not permitted`. These changes have not been visually verified or screenshot-tested in this environment. Native select popups, focus appearance and mobile rendering require browser review. No successful browser evidence is claimed.

Primary references:

- https://ui.shadcn.com/docs/installation/manual
- https://github.com/lucide-icons/lucide/blob/55782beff3a0133df79c417eb68f96e8f19e2404/LICENSE
