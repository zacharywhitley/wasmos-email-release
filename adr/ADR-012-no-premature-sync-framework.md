# EMAIL-ADR-012 — Reusable synchronization primitives without premature generalization

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Many future WasmOS capabilities will want the same ingredients as email:
local materialization, incremental sync, durable checkpoints, mutation
reconciliation, transactional events, background execution (§28). It is
tempting to build a "generic external-system sync framework" first and
then make email a user of it.

Historically, premature generic sync frameworks either over-fit the
originating domain (generating leaky abstractions elsewhere) or
under-constrain the semantics (making every consumer re-implement the
important parts). Neither helps.

## Decision

- Email implements its sync engine using **narrow, well-named reusable
  primitives**: checkpoint-management, change-batch-application,
  lease fencing, retry/backoff, transactional-outbox publication,
  mutation journal, reconciliation coordination, materialization policy.
- These primitives live inside `wasmos-email-sync` initially. They are
  deliberately **not** exposed as a public WasmOS capability at E0.
- When a second substantial capability (calendars, contacts, cloud files)
  needs the same machinery, the campaign at that time extracts the
  demonstrated-common primitives into shared crates — informed by two
  real use cases, not one.
- Email-specific concepts (MIME, IMAP UIDVALIDITY, mailbox membership,
  threading) stay inside email and **never** leak into a future generic
  layer.

## Consequences

Positive:
- Email ships correct primitives, informed by actual provider quirks,
  rather than a half-right generic one.
- Future extraction is guided by two concrete consumers' needs.
- No commitment to an abstraction we don't yet know we need.

Negative / to manage:
- When calendars arrive, there will be some duplicated code between
  email-sync and calendar-sync until the second consumer stabilizes.
  That is explicitly acceptable per §28.2.
- Watch for any temptation to add a knob "just in case another capability
  will want it" — resist.

## References

- Directive §28 (reusable synchronization infrastructure), §28.2
  (extraction policy)
