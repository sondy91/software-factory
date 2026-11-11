# ADR 0002: Agent authorization and delegated credentials

Status: proposed. This is a design boundary, not a claim that the current evaluation implements a broker, durable identities, or an approval service. Track implementation and verification separately before relying on it.

## Decision

The operator delegates a bounded task to a run, rather than giving a model general access to an account. A trusted controller issues a short-lived, authenticated run identity binding the delegating person, task and issue, attempt, allowed resources and operations, expiry, and policy version. Agent-supplied descriptions are context, never authority to expand that grant. See the [request flow](../diagrams/agent-authorization.mmd).

```mermaid
flowchart LR
    Operator["Operator: scoped delegation"] --> Controller["Controller: run identity and expiry"]
    Controller --> Worker["Worker: typed request"]
    Worker --> Broker["Broker: authenticate and enforce policy"]
    Broker --> Policy["Hard limits and contextual evaluation"]
    Policy -->|"approval required"| Approval["Human: exact action and expiry"]
    Approval --> Broker
    Broker -->|"authorized action; scoped credential"| Provider["Protected system"]
    Provider -->|"filtered result"| Broker
    Broker -->|"minimum result"| Worker
    Broker --> Audit["Redacted decision and outcome record"]
```

The worker sends a typed request containing the run identity, operation, target, parameters, and unique request ID to a broker. The broker authenticates the caller and independently obtains the delegation and policy. It rejects expired, revoked, malformed, replayed, or out-of-scope requests. Deterministic rules enforce hard limits first; optional contextual evaluation can narrow a permitted request or require approval but cannot override a denial. If context is unavailable or uncertain, deny or request review according to policy; never assume consent.

An approval is a specific, expiring authorization for the exact action, resource, parameters and run. It identifies the approver and policy version. The broker revalidates identity, expiry, policy, target state, and approval binding immediately before execution. Changed inputs or expired authority require a new decision. A retry after an uncertain external response must reconcile the provider state before another write; a request ID alone does not guarantee exactly-once execution.

The broker performs approved operations using narrowly scoped credentials held outside the model and worker. It returns only the minimum typed result needed for the task, not raw secrets, bearer tokens, cookies, or unnecessary provider payloads. If the provider requires credentials in a client, use a constrained execution adapter or short-lived capability rather than copying a long-lived secret into the worker. Revocation, rotation, and provider-specific limits remain implementation requirements.

## Examples

| Request                                                   | Decision                                 | Reason                                                                                                                                    |
| --------------------------------------------------------- | ---------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| Read the assigned issue using the run's scoped read grant | Allow                                    | The issue, operation, and run are within an unexpired delegation.                                                                         |
| Delete another repository or push to a protected branch   | Deny                                     | The resource or operation falls outside deterministic policy.                                                                             |
| Publish a reviewed draft PR to the assigned repository    | Require approval when policy requires it | An operator reviews the exact repository, branch, commit and proposed PR before a scoped write; a changed head invalidates that approval. |

Actual approval requirements come from current operator instructions and repository policy. Approval cannot grant an otherwise forbidden operation unless an authorized policy owner changes the policy through a separate process.

## Records and boundaries

Record run and request IDs, delegated actor, policy version, action and resource identifiers, verdict, timestamps, approval identity and expiry, and a redacted result or reconciliation status. Avoid secrets, raw prompts, provider payloads, and sensitive account data. Set retention and access controls before deployment; a log is not a safe place for raw credentials. Access to the audit record does not authorize the action it describes.

Authorization and execution isolation are separate controls. A policy broker cannot stop a process that can directly access a credential or service; the runner must restrict filesystem, network, credentials and tool access so calls cannot bypass it. Conversely, a sandbox does not decide whether an in-scope request is appropriate. The current local evaluation uses a dedicated profile and operator-side publisher; it is not this broker.

[WorkOS Airlock](https://workos.com/airlock) is a design reference for deterministic and intent-aware decisions, human approval, and audit. Its availability and behavior may change. No vendor, policy engine, data-sharing arrangement, or external service has been selected. Evaluate privacy, failure modes, bypass resistance, latency, and offline behavior before implementation.
