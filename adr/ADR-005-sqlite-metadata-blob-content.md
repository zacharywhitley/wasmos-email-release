# EMAIL-ADR-005 — SQLite metadata with existing WasmOS blob storage

**Status:** Proposed (pending audits 03 and 04)
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Email storage has two very different access patterns:
- **Metadata** — highly structured, transactional, indexed, predominantly
  small rows (identities, addresses, flags, memberships, checkpoints,
  pending mutations, submissions, event journal).
- **Content** — large, immutable or versioned, streaming (raw MIME, body
  text, HTML, attachments). Loading attachments into a metadata transaction
  scales badly and blocks other writers.

The directive mandates both: SQLite for metadata and existing WasmOS blob
storage for content.

## Decision

The email service uses:
- **SQLite** (via `wasmos-sqlite`) for the canonical metadata schema listed
  in §12.2. The email service does not introduce a parallel SQLite
  integration.
- **Existing WasmOS blob storage** (object-store / ZeroFS, per audit 04) for
  raw MIME, decoded bodies, attachments, draft bodies, and queued
  submission MIME. The email service does not introduce a parallel blob
  layer.
- A **staged-finalize protocol** (§10.5) spans the metadata/blob boundary:
  content is written to staging, verified, finalized under a durable blob
  id, then referenced from a metadata-transaction commit. Metadata never
  commits a reference to content that is not durably available.

## Consequences

Positive:
- Hot metadata queries (list inbox, show thread) never touch blob storage.
- Backups and tenant isolation can treat metadata and content separately.
- Blob store is content-addressed → raw MIME duplicated across providers
  can deduplicate, within tenant boundaries (§12.4 — cross-tenant dedup is
  disabled by default).

Negative / to manage:
- Two separate durability domains → need the staged-finalize protocol and
  a GC sweep for unreferenced staged blobs after a safe grace period.
- If audit 04 shows the object-store doesn't natively support the
  staged-finalize pattern, email implements it on top of what exists — not
  by bypassing it. Escalate if that requires changes to the shared layer.

## Evidence required

- Audit 03: SQLite transaction model, FTS5 availability, migration
  framework, host-side DB access, concurrency model.
- Audit 04: object-store streaming reads/writes, staged-finalize support
  (or lack of), content-addressing / digest layer, tenant scoping, GC.

## References

- Directive §3.1 (substrate layer), §10.5 (crash consistency), §12 (persistence
  architecture), §12.2 (logical schema), §12.4 (blob storage), §29.1 (E0
  acceptance gate)
- Audits: `03-persistence.md`, `04-blob-storage.md`
