# EMAIL-ADR-006 — Durable checkpoint and transactional event semantics

**Status:** Proposed (pending audits 03 and 05)
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Synchronization and event delivery are the two state machines most likely
to produce silent data loss or duplicate work under crash and restart. The
risks are:
- A checkpoint advances past state that was never committed (SYNC-I1).
- A domain change commits without a recoverable event (consumer never
  learns about it).
- An event publishes for state that was never committed (consumer acts on
  non-existent data).
- A worker loses its lease but still commits stale changes (SYNC-I6).

The directive requires:
- Checkpoints persist in the same transaction as committed state (SYNC-I1).
- Events persist in the same transaction as the domain change that produced
  them (§18.3) — "transactional outbox" pattern.
- At-least-once delivery with per-account ordering, replay within
  retention, durable consumer position (§18.4).

## Decision

The synchronization engine applies each `ChangeBatch` through a single
metadata transaction that writes:
1. Message / membership / state rows
2. `email_events` journal rows for every domain change
3. The next sync checkpoint
4. Lease-renewal evidence if applicable

Either the whole transaction commits or none of it does. There is **no**
path to commit a checkpoint without the matching journal entries, and no
path to publish an event for state that was never committed.

The committed-event dispatcher is a separate worker that polls the
`email_events` journal, publishes to the WasmOS event substrate, and
advances per-consumer offsets. Publication failures cause retry, not
in-transaction rollback.

Blob staging (ADR-005) happens **before** the metadata transaction. The
transaction only commits references to already-durable blob ids.

Lease fencing uses a monotonically increasing generation number stamped on
every commit. A worker whose generation is stale is rejected.

## Consequences

Positive:
- Satisfies SYNC-I1, SYNC-I3, SYNC-I6, and event delivery semantics.
- Consumers can replay from a durable cursor; they never see events for
  rolled-back changes.
- Formal model (TLA+, §25.1) directly maps to this structure.

Negative / to manage:
- The `email_events` journal grows with activity; retention/compaction
  policy required (audit 05 will inform the design).
- If the WasmOS event substrate doesn't offer a transactional-outbox
  helper, email ships one as a reusable primitive inside
  `wasmos-email-sync`, deliberately not generalized until a second
  capability needs it (ADR-012).

## Evidence required

- Audit 03: SQLite transaction scope — can a single transaction span
  message rows, membership rows, event rows, and checkpoint rows?
- Audit 05: what the WasmOS event substrate provides (publish API,
  subscriber API, durability, replay, ordering guarantees).

## References

- Directive §10.3 (sync transaction), §10.4 (invariants), §18.3
  (transactional publication), §25.1 (formal model), §26.4 (sync witnesses)
- ADR-005 (storage layout), ADR-009 (ambiguous submissions)
