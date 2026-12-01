# EMAIL-ADR-014 — Application ownership of workflow and presentation

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

A capability family that quietly accumulates application concerns ends up
owning things it shouldn't: user interfaces, business rules, workflow
retries, compliance policy, domain-specific validation. The result is a
"platform" that only works for one application and can't be reused
without ripping that application's assumptions out of it.

The directive is explicit (§2.1 vs §2.2, §20): WasmOS owns email client
infrastructure; applications own user interfaces, business workflows,
mail-server behaviour, and application-specific policy.

## Decision

The email service **does** own:
- Account registration and provider binding
- MIME parse/generate
- Canonical message/mailbox/membership/state model
- Durable storage (metadata + content)
- Synchronization engine, reconciliation, events
- Authorization enforcement and resource limits
- Local structured + full-text search
- Draft resources
- Outbound submission state machine
- Observability hooks, administrative primitives

The email service **does not** own, and is never extended to include:
- Email UI chrome (Vela)
- Business workflow routing (TIE channels)
- Mail server behaviour (future mail-server app)
- Email marketing / mailing-list management (applications)
- Domain-specific interpretation (clinical documents, FHIR mapping,
  patient matching — belong to Teg or similar) (§20.4)
- Spam quarantine workflows (security application)
- Legal retention workflows (compliance application)
- LLM / embedding / agent pipelines (these consume email events)

Any proposed extension that overlaps the "does not own" list is rejected
and redirected to an application layer. Agents treat email content as
untrusted data; the service does not infer authority from content
(§20.3, EMAIL-I7).

## Consequences

Positive:
- The same email service supports Vela (UI), TIE (integration), agents
  (processors), and a future mail-server application (storage backing).
- CI enforcement at the dependency graph: no email crate depends on a
  Vela/TIE/agent/security-app crate.

Negative / to manage:
- Tempting application features (e.g., "an auto-reply policy") must be
  politely refused and pointed at the application layer.
- The team must be explicit in docs about what the service does not do,
  to avoid drive-by scope expansion.

## References

- Directive §1 (executive summary), §2 (scope and boundaries), §20
  (Tegmentum integration), §20.3 (agents), §20.4 (clinical), §37
  (strategic significance)
