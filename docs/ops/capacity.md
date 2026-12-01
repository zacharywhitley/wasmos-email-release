# Capacity planning

Operational sizing + retention trade-offs for a WasmOS Email Services
deployment.

## Per-account storage

### Metadata (SQLite)

| Table | Bytes per row (avg) | Rows per 1 k messages |
|---|---|---|
| `messages` | ~250 | 1 000 |
| `message_headers` | ~100 | ~20 000 (20 headers/message) |
| `mailbox_membership` | ~80 | 1 000 (one mailbox/message) |
| `flags` | ~50 | 2 000 (2 flags/message avg) |
| `attachments` | ~180 | ~400 (40% of messages attach) |
| `blobs` | ~80 | ~400 unique |
| `messages_fts` content index | ~400 | 1 000 |

**Rough total:** ~4 MB SQLite per 1 000 messages before compression /
VACUUM, ~2.5 MB after.

### Blob content (filesystem)

Entirely driven by attachment payload size. Typical consumer mix:
- Text + HTML bodies: ~15 KB per message median.
- Attachments: lognormal; p50 ~200 KB, p99 ~5 MB.

**Rough total:** ~30 MB blob content per 1 000 messages.

### 10 k-message baseline

Observed in the E2 corpus-import test:
- SQLite file: ~10 MB.
- Blob directory: ~300 KB (synthetic small attachments).
- Real-world extrapolation with full attachments: ~300 MB blob + 25 MB
  SQLite.

## FTS5 overhead

The `messages_fts` virtual table roughly doubles the storage cost of
subject + body text. For a message with 2 KB plaintext body, expect
~4 KB FTS5 content.

## Event retention

`email_events` grows linearly with mutations + ingests. Typical
mutation rate: ~5/message over a message's lifetime. Default
retention is 30 days of history — set by the operator at startup.

- 30-day window × 1000 messages/day × 5 events = 150 000 rows.
- Row size ~300 bytes → ~45 MB of event history.

## Sync cursor + lease overhead

Negligible (single row per account per provider).

## Audit log

Every mutation + admin op records ~200 bytes. Expect ~20× the message
count in audit rows when `audit_log` is persisted (v0.2).

## WAL + temp files

SQLite WAL in default mode caps at ~4 MB before auto-checkpoint. Temp
files during FTS5 index rebuild can transiently reach 2× the final
index size — budget headroom accordingly.

## Scaling planning

### Single-account target

- Up to ~500 k messages per account before SQLite query latency
  degrades noticeably (depending on index selectivity).
- FTS5 search p95 remains < 10 ms up to ~1 M messages.
- Beyond: shard per mailbox or split the account across SQLite files
  (v0.2).

### Multi-account target

Each account is an independent SQLite file + blob root. Concurrency
is bounded by filesystem IOPS, not SQLite locking (one connection per
account). Target: 100+ accounts per host with light traffic, 10+ with
heavy sync.

## Cache eviction + materialization policies

Content materialization levels (see `ContentState`):

- `Unavailable` — metadata only; attachments not materialized.
- `MetadataOnly` — headers stored; bodies streamed on-demand.
- `PartiallyMaterialized` — text bodies cached; attachments
  on-demand.
- `Materialized` — full content including attachments.

Operators set a per-account budget; the eviction policy demotes
materialization level oldest-first when the budget is exceeded.
Eviction is local only — never deletes from upstream (EMAIL-I14).
