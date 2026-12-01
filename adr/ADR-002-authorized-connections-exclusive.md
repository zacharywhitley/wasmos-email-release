# EMAIL-ADR-002 — Authorized connections exclusively own provider connection authority

**Status:** Proposed (pending audit 01)
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

The email service connects to several kinds of external providers: IMAP and
SMTP servers over TCP+TLS, Gmail API and Microsoft Graph over HTTPS, and
JMAP over HTTPS. Each requires credentials (OAuth2 tokens, SASL creds, app
passwords) and some require long-lived connections (IMAP IDLE).

Introducing an email-specific credential vault, OAuth manager, or network
permission mechanism would:
- Duplicate work already done by the existing `wasmos-host-network` and
  authority-model substrate
- Create two credential storage surfaces to attack and audit
- Fragment revocation semantics (a user revoking one credential elsewhere
  wouldn't affect email)
- Violate EMAIL-I1 (guest components must never see provider credentials)

## Decision

The email service shall acquire **every** provider connection — TCP+TLS for
IMAP/SMTP, HTTPS for Gmail/Graph/JMAP, and any protocol-level authentication
step — exclusively through the wasmos authorized-connections substrate.

The email domain engine owns:
- Account registration (bind an account to an authorized-connection
  reference, never to raw credentials)
- Connection lease request and release
- Translating provider protocol semantics onto an authorized stream

The email domain engine does **not** own:
- Credential persistence
- OAuth refresh
- TLS policy
- Endpoint authorization

Those responsibilities remain in the existing substrate.

## Consequences

Positive:
- Single point of enforcement for credential handling.
- Revocation at the connection layer automatically terminates email access.
- Browser deployment can plug in an alternate authorized-connection
  provider (e.g., a service-worker-mediated HTTP bridge) without touching
  email code.

Negative / to manage:
- If the current substrate doesn't support long-lived connections suitable
  for IMAP IDLE (gap R0-01), email either waits for the substrate to add it
  or falls back to polling-only sync — in which case the gap is documented,
  not bypassed (per §29.1 acceptance gate).
- If Gmail/Graph OAuth refresh isn't currently integrated with
  authorized-connections, the email campaign must drive that work rather
  than build its own refresher.

## Evidence required (audit 01)

- Canonical trait/resource representing an authorized outbound stream
- How a host-side capability obtains TCP+TLS and HTTPS leases
- Credential lifecycle integration points
- Whether long-lived push/IDLE connections are already supported
- Reference consumers (s3-wasm, identity-wasm, aws-sigv4-wasm, etc.)

## References

- Directive §5 (authorized-connections integration), §22.1 (threat model:
  credential theft), §22.2 EMAIL-I1 and EMAIL-I12, §29.1 (E0 acceptance),
  §31.1 (architecture enforcement)
- Audit: `/audit/01-authorized-connections.md`
