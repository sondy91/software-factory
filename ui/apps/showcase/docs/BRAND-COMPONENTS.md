# Brand and control components

`LiveforgeUI.BrandComponents` provides `brand_logo`, `loading_indicator`, `form_field`, and `shared_button`. Each is a Phoenix function component. `fixture(name, variant)` supplies attributes for catalog and story examples; button examples supply their own slot content.

The logo requires a unique caller-provided `id`. Its `name` attribute supplies both the wordmark and the accessible name (default: `Software Factory`); it contains no fixed product name. Choose `lockup` or `mark`, `monogram` or `sigil`, and `sm`, `md`, or `lg`. Decorative logos are hidden from assistive technology; nondecorative marks have a text alternative. The original vector artwork is an interpretation of the supplied shapes, not an exact logo asset or a trademark claim.

Loading indicators require a unique `id`, offer `spinner` and `brand` variants, and announce their label once through a status region (default: `Loading…`). Reduced-motion users see a static spinner. The existing form_field entry point now forwards to InputComponents.input_field. Form fields require `id`, `name`, and `label`; help and errors are associated with the input. Values and errors are supplied by the host; do not populate password fields from submitted parameters. Shared buttons forward global attributes and events, disable themselves while loading, and accept their text in the default slot.

The original component code and artwork are MIT licensed. Petal components remain under their existing MIT license; see `vendor/petal_components/LICENSE.md`.
