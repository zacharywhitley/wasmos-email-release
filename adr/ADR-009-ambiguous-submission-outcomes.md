# EMAIL-ADR-009 — Explicit ambiguous submission outcomes

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

SMTP submission is not inherently idempotent. The client can transmit the
full message, the server can accept it, and the TCP connection can drop
before the 250 OK is observed. At that point the correct answer is
"outcome unknown" — not "failure." Treating it as failure and automatically
retrying can duplicate recipient delivery; treating it as success can hide
real failures.

Beyond SMTP:
- Gmail API submission after a 5xx on the final poll — unknown.
- Graph submission after a 504 — unknown.
- JMAP `EmailSubmission/set` with a network drop mid-response — unknown.

This is a shared risk across every provider.

## Decision

The submission state machine (§17.2) includes a first-class state
`outcome-unknown`. The behaviours:

1. Submissions enter `outcome-unknown` when the ambiguity actually occurred
   (connection dropped post-transmission, provider returned an
   indeterminate response, idempotency lookup unavailable).
2. The service **never** silently converts `outcome-unknown` to
   `failed` (EMAIL-I13).
3. Automatic retry of `outcome-unknown` submissions is **not** performed
   unless either (a) the provider supports a reliable idempotency lookup
   (adapter declares the capability) and that lookup confirms failure, or
   (b) an explicitly configured policy / an authorized caller decision
   acknowledges the possibility of duplicate delivery.
4. Idempotency keys are accepted on the public submission interface and
   enforced locally (§17.4): repeated same-key+same-payload calls resolve
   to the same local record; same-key+different-payload is a conflict
   error. This is **local** idempotency; it does not guarantee exactly-once
   external delivery.
5. The WIT error variant exposes `outcome-unknown` to callers who have
   authority to inspect submission state (§7.1).

## Consequences

Positive:
- Callers who care about exactly-once (financial notifications, clinical
  data) can inspect the state and make an informed choice.
- Audit records retain the ambiguity; operators can reconcile against
  recipient-reported state when the provider offers no reliable lookup.
- Formal model (§25.2) can prove no automatic duplication.

Negative / to manage:
- Operators must occasionally make manual retry decisions. Operational
  documentation (§27.3, §29.9) covers this.
- UI-level applications (Vela) must render the unknown state without
  defaulting to either "sent" or "failed" — a potential source of
  confusion unless documented well.

## References

- Directive §9.3 (SMTP boundary details), §17.5 (ambiguous SMTP outcomes),
  §17.6 (recipient-level outcomes), §25.2 (submission formal model),
  §22.2 EMAIL-I13
- Witnesses: SEND-05, SEND-06, SEND-09, SEND-10, SEND-11, SEND-12
