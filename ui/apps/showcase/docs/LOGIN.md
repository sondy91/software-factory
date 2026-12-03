# Login preview

`LiveforgeWeb.LoginComponents.login_form/1` composes the shared logo, fields and buttons into a sample login form. Give each instance a unique `id` and a state from `Liveforge.LoginPreview.initial/1`. The supported fixtures are `default`, `invalid`, `loading`, `sso`, and `disabled`.

`LiveforgeWeb.LoginLive` provides an isolated interactive composition. Its buttons simulate a brief loading state and show a preview notice. They do not authenticate, redirect, start a session, contact a provider, or store credentials. The displayed email and password are fixed, read-only samples outside a form, so there is no credential submission or form serialization. Event handling only considers the action and the current context token, and discards all other parameters. Context and timer checks prevent a previous interaction from updating a newly loaded preview.

This component is a UI preview, not an authentication implementation. A real application needs a separate integration with appropriate credential handling, validation, session management, and an authentication provider. Do not enable the sample inputs and treat the preview as a working login.

The reusable `login_form` accepts `brand_name` (default: `Software Factory`), which is forwarded to the logo and used in the instance copy. Application-specific product names belong in caller attributes, not component names or fixed defaults.
