# EMAIL-ADR-008 — SMTP submission without SMTP server operation

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

The directive explicitly separates two capabilities that superficially
share the name SMTP:
- **SMTP submission** (RFC 6409, port 587, authenticated, TLS required by
  RFC 8314) — a client capability sending a specific authorized message
  to a specific provider. This is in scope (§2.3).
- **SMTP server operation** — listening on port 25, routing between
  internet domains, resolving MX records, operating as a mail transfer
  agent. This is out of scope and never acquires a production dependency
  in WasmOS (§2.2, §2.3).

## Decision

WasmOS ships SMTP submission as a provider adapter inside the
`wasmos-email-provider-smtp` crate. Its behaviour is strictly:
- Connect to an **authorized** SMTP submission endpoint
  (configured per-account; typically 587/STARTTLS or 465/implicit-TLS)
- Authenticate using an approved SASL mechanism (XOAUTH2, PLAIN under TLS,
  SCRAM-SHA-*, app passwords where permitted)
- Submit an **explicitly authorized** message (sender identity and
  recipients checked against the grant's constraints)
- Track outcome per recipient, record ambiguous outcomes (SEND-11, see
  ADR-009)

WasmOS does **not** ship any of:
- A listener socket accepting inbound SMTP
- MX record resolution for autonomous delivery
- A relay path between internet domains
- A routing table or domain-delivery policy

The §31.1 architecture-level CI check targets dependency graph shape and
service-registration — it does not grep for the substring `smtp`, which
would false-positive on the submission adapter.

## Consequences

Positive:
- Completes the email client story end-to-end.
- Leaves mail-server territory to a future application that may consume
  WasmOS email storage, canonical model, authorization, and events, but
  ships its own SMTP listener as an application concern.

Negative / to manage:
- The distinction is subtle; documentation must repeat it clearly.
- The WIT interface `wasmos:email/submission` must be careful not to
  accept patterns (e.g., arbitrary relay endpoints, no sender identity)
  that would silently build toward relay behaviour.

## References

- Directive §2.2 (out of scope), §2.3 (SMTP boundary), §9.3 (SMTP
  submission requirements), §17 (outbound submission service), §22.2
  EMAIL-I12, §31.1 (enforcement)
- RFC 6409 (message submission), RFC 8314 (TLS for submission/access),
  RFC 7628 (OAuth SASL)
- ADR-009 — ambiguous submission outcomes
