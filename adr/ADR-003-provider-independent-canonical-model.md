# EMAIL-ADR-003 — Canonical email model is provider-independent

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Four production provider surfaces are in scope (IMAP, JMAP, Gmail API,
Microsoft Graph) plus a local provider and future extensions. Each has
distinct semantics for identity, mailbox membership, mutability, and
synchronization. A single flat message table — or a model derived from any
one provider — would either:
- Force other providers to emulate that provider's semantics (lossy,
  violates §2.1 "lossless preservation"), or
- Leak provider-specific concepts into the application-facing API,
  breaking the portability goal of §1.1.

## Decision

A single **canonical email domain model** sits between provider adapters
and the application-facing WIT. All providers produce normalized changes
against this model. The model preserves at least the four identity
distinctions (local, provider, RFC Message-ID, content digest) and models
mailbox membership as a multi-valued relation (so Gmail labels and IMAP
single-folder membership share one representation).

The application-facing WIT (`wasmos:email`) exposes only canonical types.
Provider-specific extensions, when justified, go through separate explicitly
authorized extension interfaces — never through the portable interfaces.

## Consequences

Positive:
- Adding a new provider does not change the public API or the storage
  schema; it only adds an adapter.
- Guest components work the same against IMAP, Gmail, Graph, and JMAP.
- Future providers (POP3 import, PST/OST, mail-server backend) consume the
  canonical model.

Negative / to manage:
- Canonical model complexity must cover the richest provider semantics
  (Gmail-style multi-label membership) without over-fitting to any.
- Provider-specific features (e.g., Gmail history ID, Graph delta tokens)
  must live inside adapter-private state, not canonical tables.

## Enforcement

- `wasmos-email-types` (canonical model crate) depends on **no** provider
  crate — enforced by a CI dependency-direction check.
- Adapters produce only `ChangeBatch` values; they never write directly to
  canonical storage (also enforced architecturally per §8.4).

## References

- Directive §1.1 (provider independence), §3.1 (layer isolation), §6
  (canonical model), §8 (provider adapter architecture), §31.1 (CI
  enforcement)
