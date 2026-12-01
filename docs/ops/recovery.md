# Recovery runbook

Operational procedures for every crash + corruption scenario the
sync layer is designed to recover from (directive §27 witness).

## Service restart with clean state

Scenario: the host process restarts after an orderly shutdown.

- Procedure: nothing special. Open the SQLite DB and the blob root
  through `Store::open`; the schema runner re-applies V1 as a
  no-op; the outbox re-reads any un-acked events on resubscribe.
- Expected: zero data loss, zero duplicate events.

## Mid-sync crash during ingest

Scenario: the process is killed while `SyncEngine::fetch_all` is
mid-page.

- Procedure: open normally. The provider cursor is persisted after
  each successful page, so recovery resumes at the next
  un-fetched page. No partial messages land — the message +
  headers insert is one SQLite transaction per message.
- Expected: at-least-once semantics on message delivery; the
  canonical model dedups by `(account_id, provider_message_id)`
  on next ingest.

## Mid-submission crash

Scenario: the process is killed after `SubmissionService::enqueue`
but before `attempt` completes.

- Procedure: open normally. The submission row persists in
  `submissions` with `state = Queued`. The service scheduler
  (lands with E6-S2 live wiring) re-attempts on next startup.
  R03 duplicate-send prevention kicks in on retry.
- Expected: the message is either sent exactly once or, if the
  provider is unreachable, remains Queued until it is.

## Ambiguous submission outcome

Scenario: SMTP accepted DATA but the TCP connection dropped
before the 250 response.

- Procedure: the submission row persists with
  `state = Ambiguous`. The service scheduler does NOT auto-retry.
  An admin (or an app plugging in a policy) acknowledges the
  ambiguity. On retry, `SubmissionService::attempt` first calls
  `SubmissionSink::find_by_message_id` to check whether upstream
  already has the message; if so, it records `Sent` without
  resending. If not, it attempts the send again.
- Expected: no duplicate send under any outcome.

## Blob orphan after crash

Scenario: `StagedBlob::write_all` ran but `finalize_blob` never
completed.

- Procedure: `Store::sweep_unreferenced` finds and removes the
  orphaned staging file. The schema runner also stamps the sweep
  as part of the admin-triggered GC path.
- Expected: no orphaned storage after a sweep pass.

## UID validity change

Scenario: an IMAP server rotates UID validity (or the mock-IMAP
provider calls `bump_uid_validity`).

- Procedure: the next `fetch_window` call returns
  `ProviderError::UidValidityChanged`. The sync engine responds
  with a full resync of that mailbox — discard the local cursor
  and re-fetch from offset 0.
- Expected: no stale references to pre-reset UIDs; local message
  identity (by `MessageId`) survives the reset because local ids
  are stable across provider id rotations.

## SQLite schema upgrade

Scenario: a newer binary reads an older DB.

- Procedure: `SchemaRunner::ensure` detects the lower version in
  `schema_meta.version` and re-applies V1 schema diffs that are
  additive. Non-additive migrations register a V2+ step.
- Expected: forward-compatible open on older DBs.

## Older binary reads newer DB

Scenario: a binary built against V1 opens a DB written by a
future V2 binary.

- Procedure: `SchemaRunner::ensure` returns
  `SchemaError::NewerThanBinary`. The service refuses to start.
  Operator intervention required: either upgrade the binary or
  copy the DB to a snapshot and re-sync from providers.
- Expected: no silent corruption of future-shape rows.

## Lease fencing on a split-brain writer

Scenario: two sync workers hold the same account lease but one
has an older generation.

- Procedure: both writers attempt to publish; the stale one's
  commit returns `OutboxError::LeaseLost`. The worker drops the
  lease and exits.
- Expected: exactly one writer commits per generation.

## Audit log consistency

- The `audit_log` table (lands with E4-S2 persistent audit) captures
  every mutation. If the audit sink is behind, the service
  continues; the audit log is explicitly best-effort for the
  in-memory variant. The SQLite sink (v0.2) will commit audit
  rows in the same transaction as the mutation.
