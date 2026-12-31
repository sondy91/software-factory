# Grok ACP synthetic smoke

On 2026-12-26, Grok Build CLI 2.0.25 completed a synthetic ACP prompt with `grok-4.7` using the authenticated `~/.software-factory/grok` profile. The CLI's model list identified `grok-4.7` as available. The operator confirmed auto top-up was not enabled; the Grok dashboard previously showed a $0 credit balance and the CLI reported 0% included usage before the test. After the test, the CLI reported $0 additional usage. The billing interface did not independently show the auto top-up status, and its $0 spending cap was rejected. These observations do not guarantee future billing behavior.

The probe uses cached profile authentication, strips inherited API and publishing credentials, pins the first-party model, requests Grok's native sandbox, disables built-in tools, subagents, web search and cross-session memory, and rejects ACP client operation requests. It uses a disposable working directory and a fixed synthetic prompt. It does not provide the model access to a Factory workspace. Run only after confirming the account cannot incur extra charges and has included allowance remaining:

```sh
python3 scripts/grok_acp_smoke.py --confirm-included-only
```

The confirmation flag records the operator's assertion for this individual smoke. It is not an automatic spending control. The CLI's pay-as-you-go field reported `unlimited`; the Factory must not treat that field as proof that spending is disabled. Do not automate paid fallback or third-party model selection. A missing profile, absent confirmation, invalid timeout, authentication failure, ACP failure, wrong response, or deadline fails the probe. The protocol fixture can be tested without inference with `python3 scripts/grok_acp_smoke_test.py`.

This is a host-side protocol and inference smoke, not a production adapter, a complete filesystem isolation proof, or a Factory dispatch. It does not record a durable attempt, preserve a review checkpoint, prove cancellation of all descendants, or enforce a billing limit. Container dispatch remains disabled; Grok must not be marked supported for Factory dispatch until those gates pass.
