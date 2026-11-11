# ADR 0003: Local privacy boundary for personal automation

Status: proposed, not implemented. This later workstream does not describe protections provided by the current Symphony evaluation. The initial proof uses synthetic accounts only.

## Boundary

A remote caller may request an explicitly delegated, typed operation from a local gateway. The request carries an authenticated caller, task and run IDs, permitted operation, resource scope, approved result fields, expiry and unique request ID. Local policy checks a trusted delegation independently of the request; the caller's text or model instructions cannot enlarge authority. Expired, replayed, ambiguous, unauthorized or out-of-scope requests fail closed, with no browser action. A human may approve a narrowly specified action if policy allows; changes in action, resource, fields or expiry require a new decision.

```mermaid
flowchart LR
    Cloud["Cloud caller: typed request"]
    subgraph Host["User host: private execution boundary"]
        Gateway["Local gateway: authenticate and authorize"]
        Gateway --> Model["Local model"]
        Gateway --> Runner["Sandboxed browser and tool runner"]
        Model --> Runner
        Runner --> Browser["Separate browser profile and session"]
        Credentials["Local credential store"] --> Runner
        Runner --> LocalAudit["Redacted local audit"]
        Gateway --> Filter["Typed result and field allowlist"]
        Runner --> Filter
    end
    Cloud --> Gateway
    Runner -->|"default-deny egress; approved destinations only"| Target["Approved account service"]
    Filter -->|"approved fields only"| Cloud
```

The [diagram source](../diagrams/local-privacy-boundary.mmd) is versioned alongside this decision. The local model and runner cannot assume the cloud caller's permissions. Browser state is isolated from the user's ordinary profile and other runs, and the local credential store releases only scoped access needed by the approved operation. Credentials, cookies, screenshots, raw account data, model inputs containing private data, and sensitive logs stay on the host. Local access and retention controls are necessary; local storage alone is not a confidentiality guarantee.

Network egress is default-deny at a boundary the worker cannot modify. An operator-maintained allowlist identifies exact authorized destinations and needed protocols; DNS, redirects, subresources, proxying, and destination changes must be checked without permitting bypass. Blocked destinations and out-of-scope browser actions stop the operation, produce a bounded local reason, and do not trigger automatic permission changes. Explicit provider endpoints are required for any permitted remote inference; the privacy proof below uses a local model and does not send private prompts to a cloud model.

## Results and audit

The gateway validates a typed response with `request_id`, `status` (`ok`, `denied`, or `error`), and an operation-specific `fields` object. Only fields explicitly authorized for that operation and delegation may leave the host. Reject unknown fields, raw page content, screenshots, credentials, unstructured error messages, and values that fail validation. A failed filter returns a generic error, not the raw data. A schema is necessary but insufficient: field semantics and tests must also prevent data from being hidden in otherwise allowed strings.

Record request identity, delegator, policy version, operation, decision, approval identity when applicable, timestamps and outcome locally with sensitive values omitted. Remote audit receives only approved metadata. Review retention, local access, credential revocation and uncertainty reconciliation before deployment. Never automatically retry an uncertain side effect.

## Later read-only proof

1. Use a synthetic account with fabricated data, a local model, a distinct browser profile and a test gateway with network isolation enforced outside the runner.
2. Delegate one read-only operation and return only a specified synthetic field. Confirm the result and local audit match the approved request.
3. Attempt an unauthorized click or write, an expired or changed delegation, and access to a blocked domain including a redirect; verify each stops before the action or connection.
4. Inject a cookie, screenshot, raw page body and sensitive value into candidate results and errors. Verify the output filter rejects them and no such data appears in remote responses or logs.
5. Verify cleanup and revocation on the test host; document measured limitations and any bypass before moving beyond synthetic accounts.
