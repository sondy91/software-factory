# Structure foundations source review

Reviewed generic structure components, specimens, consumer migrations and sheet CSS without a browser.

Resolved findings:
- Grouped fields and multiple toggles now preserve caller aria-invalid when no error string is provided, matching existing fields.
- Explicit native th/td rendering replaces a dynamic-tag scope attribute that produced a compiler warning.

Follow-up review found no remaining source blockers. Sheet animation names and closing class align with the existing Petal lifecycle; reduced motion disables animation and the hook closes immediately.

Evidence: 260 server tests, 43 HTTP rendering checks, build/compiled-style checks, prior interaction/avatar hook checks and theme checks. Browser focus, rendering, mobile, screen readers and reconnect behavior are unverified.
