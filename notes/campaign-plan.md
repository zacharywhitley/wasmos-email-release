# EMAIL-1 Campaign Plan — remaining work

Written 2026-12-01 (after session 4). Spans every slice from current state through
release 0.1 acceptance (directive §34 + §35 money test). Each slice carries a
**scope**, **deliverables**, **tests**, **exit criteria**, and an estimated
session count at Opus 4.7 effort. The map against the §34 acceptance conditions
(A-01..I-06) is listed at the end.

The current working tree holds:

- E0 (audit + gate): **complete**
- WIT package skeleton (`types`, `accounts`, `messages`, `search`, `world`): **complete**
- `wasmos-email-types` canonical model + proptest invariants (E1-S1): **complete**
- `wasmos-email-mime` whole-buffer parser frontend (E1-S2.1): **complete**
- `wasmos-email-mime` streaming attachment sink (E1-S2.2): **complete**
- 40 tests passing across `email-types` + `email-mime`; nothing committed.

Everything below is **not started**.

---

## Phase E1 — canonical model + MIME framing (finish)

Two more slices complete E1.

### S3 — MIME builder + sanitizer hook (~1 session)

**Scope.** Outbound counterpart to the S2.x parse path; ADR-013 policy-free
preservation; SEC-11 header-injection prevention.

**Deliverables.**
- `wasmos-email-mime::builder::MailBuilderFrontend` implementing the existing
  `Builder` trait over `mail-builder` 0.4.
- `MessageSpec` — owned, provider-independent build spec: envelope addresses,
  typed headers, `BodySpec::{Plain(String), Html(String), Alternative{plain, html}}`,
  attachment parts (`Vec<AttachmentSpec>` with filename, content-id, disposition,
  media-type, byte source: `Bytes(Vec<u8>)` or `Streamed{digest, len, open: Box<dyn FnOnce() -> Reader>}`).
- `HeaderValue` typed constructor API: `HeaderValue::text("…")` rejects `\r`, `\n`, `\0`,
  bare CR/LF, and NUL; returns `BuildError::ControlCharInHeader`. All structured
  header types (`AddressList`, `MessageId`, `Date`) route through this choke
  point — the raw `HeaderValue::unchecked` constructor is `pub(crate)` only.
- `Sanitizer` trait: `fn sanitize_html(&self, input: &str, ctx: &SanitizerCtx) -> Cow<'_, str>`
  — the core service stays policy-free per ADR-013. Default impl is `NoopSanitizer`;
  Vela or a security app plugs in `AmmoniaSanitizer` / `RwebSanitizer`.
- Plumbing: `MailBuilderFrontend::build(spec, sanitizer)` so the sanitizer runs
  on `html` body + inline parts before MIME serialization.

**Tests.** `tests/mail_builder_frontend.rs`:
- plaintext round-trip through `MailParserFrontend` yields the same headers + body
- multipart/alternative with `NoopSanitizer` preserves HTML byte-for-byte
- `\r`/`\n` in display-name rejected → `ControlCharInHeader`
- `\r`/`\n` in subject rejected
- `\r\n` smuggling attempt in a header value rejected (SEC-11 witness)
- round-trip with inline attachment (content-id matches)
- attachment with `filename="../etc/passwd"` builds; does not path-traverse
  (the filename is a MIME label, not a filesystem path)
- MessageId generator: idempotent for the same `(local_part, domain)`, unique
  across calls

**Exit.** `cargo test -p wasmos-email-mime` → S2.1 + S2.2 + S3 tests all green;
`cargo check` clean across all six email crates.

### S4 — differential harness vs Python `email` (~1 session)

**Scope.** Directive §26.2 valid-implementation-variance tolerance. Not run in
CI yet; lives behind `--features differential` to keep the Python bridge out of
the default build.

**Deliverables.**
- `crates/wasmos-email-mime/tests/differential/`:
  - `harness.rs` — runs a vector through `MailParserFrontend` and through a
    sidecar Python subprocess (`python3 -I ./harness/parse.py`) that uses
    stdlib `email.parser.BytesParser`.
  - `harness/parse.py` — reads one message per invocation, writes a canonical
    JSON representation: header list, part tree, decoded bodies as
    `{kind, text_or_b64}`, byte offsets.
  - `NormalizedParsed` — intermediate form both sides reduce to for diffing
    (lower-cased header names, charset-decoded bodies, whitespace-stripped
    header values).
  - `DivergenceRecord { vector_id, dimension, ours, theirs }` + categorisation
    (`WhitespaceOnly`, `EncodedWordAmbiguity`, `BoundaryTolerance`, `Unknown`).
- Fixture corpus (~30 messages) committed under `tests/corpus/`: plain ASCII,
  UTF-8, Latin-1, RFC 2047 Q + B encoded-words, nested rfc822, obvious MIME
  boundary edge cases (e.g. CRLF before `--boundary`).

**Tests.** `cargo test -p wasmos-email-mime --features differential --test
differential_harness` reports agreement + bucketed divergences. A divergence
is expected on known-tolerance cases; any `Unknown`-bucket divergence fails
the test.

**Exit.** Documented agreement rate ≥95% on the corpus; every disagreement
either categorised or filed as a concrete `wasmos-email-mime` bug.

---

## Phase E0.5 — adapter crates (unblockers for E4+)

Four gaps (R0-01, R0-02, R0-04, R0-11) resolved per gate decision D1 as
email-owned narrow adapters, ADR-012. Order matters: G1 and G2 are peers; G4
consumes both.

### G1 — `wasmos-email-transport-tcp` live (~1 session)

**Scope.** Resolves R0-01 (no TCP+TLS transport).

**Deliverables.**
- `TransportProvider` impl registered against `wasmos_transport_trait::TransportRegistry`.
- `rustls` 0.23 with `ring` CryptoProvider (workspace-wide pin flip — see
  Cross-cutting §Dep flips below).
- Four modes, each returning an `AsyncRead + AsyncWrite` pair:
  - Plain TCP (for STARTTLS negotiation).
  - Implicit TLS (IMAP 993, SMTP 465) — `rustls::ClientConnection` wrapping a
    fresh TCP stream.
  - STARTTLS upgrade (IMAP 143 after `STARTTLS` command, SMTP 587 after
    `STARTTLS`) — takes an owned plain stream, returns a TLS stream.
  - Server-name verification via `rustls` default `WebPkiServerVerifier` with
    a root cert store loaded from `rustls-native-certs` 0.7.
- `TransportError` → `EmailError::ConnectError` / `TlsError` / `Unreachable`.

**Tests.** `crates/wasmos-email-transport-tcp/tests/`:
- `plain_tcp.rs` — opens 127.0.0.1 + closes.
- `implicit_tls_mailpit.rs` — spawns `mailpit` as a child process (skipped in
  CI without `MAILPIT_PATH`; documented in README), connects on its SMTPS
  port, verifies handshake.
- `starttls_dovecot.rs` — same shape against Dovecot via `docker compose up
  -d dovecot` fixture; skipped unless `DOVECOT_PORT` set.
- Unit test: invalid SNI name fails handshake with `TlsError::BadCert`.

**Exit.** Both integration harnesses pass locally; `cargo check` across workspace
remains green with the `ring` provider flip (no `aws-lc-rs` features leaked
through downstream consumers).

### G2 — `wasmos-email-http` live (~1 session)

**Scope.** Resolves R0-02 (no `AuthorizedHttpsClient`).

**Deliverables.**
- `AuthorizedHttpsClient` wrapping `wasmos:host/http-streaming`.
  Constructor takes `Arc<dyn TokenProvider>` from `wasmos-tokens`.
- `send(req) -> Result<Response, HttpError>`:
  - Attaches `Authorization: Bearer <token>` from the provider.
  - On 401 with a known provider error-body shape → `TokenProvider::refresh()`
    → retry once. Second 401 → `HttpError::Unauthenticated`.
  - On 429 or 5xx with `Retry-After` → `EmailError::rate_limited(.., retry_after_ms)`.
    (Caller decides whether to sleep + retry; this crate does not.)
- Streaming request + response bodies (`AsyncRead` + `AsyncWrite`), needed for
  Gmail attachment upload / download without Vec round-trip.
- TLS verification goes through `rustls` identically to G1 (shared provider).

**Tests.** `crates/wasmos-email-http/tests/`:
- `fake_oauth_server.rs` — in-process `hyper` server mints a token, verifies
  the client sends it on the Authorization header.
- `refresh_on_401.rs` — fake server returns 401 once, 200 the second time;
  assert `TokenProvider::refresh()` called exactly once.
- `rate_limited.rs` — fake server returns 429 + `Retry-After: 30`; assert
  `EmailError::rate_limited(retry_after_ms = 30_000)`.
- `streaming_upload.rs` — 10 MB random payload uploaded to in-process server,
  byte-exact on arrival, peak memory < 1 MB.

**Exit.** Four integration harnesses pass; `cargo-geiger` clean (no `unsafe`).

### G4 + G6 — `wasmos-email-sync` live (~2 sessions)

**Scope.** Resolves R0-04 (durable event bus) + R0-11 (long-lived connection
lifecycle). Houses the transactional outbox + connection supervisor.

**Session 1 — outbox.**
- `email_events` table schema (owned by this crate, created at startup; later
  migrated by E2's schema runner).
- `OutboxPublisher`:
  - Polls `email_events WHERE ack_at IS NULL` on an interval (default 200 ms,
    configurable).
  - Fans out to in-process subscribers through `tokio::sync::broadcast`.
  - Acks on subscriber success; retains on failure with exponential backoff.
- `ChangeEvent` envelope (already-scaffolded) gets full `payload` enum:
  `MessageIngested`, `MessageMoved`, `FlagChanged`, `Deleted`, `DraftSaved`,
  `SubmissionStateChanged`.
- `LeaseGeneration` enforcement at commit: a writer stamps its generation on
  the row; a stale generation aborts the commit with `EmailError::LeaseLost`.

**Session 2 — connection supervisor.**
- `ConnectionSupervisor` runs one long-lived connection task per account.
- Lifecycle: connect → authenticate → steady state (IDLE / long-poll) →
  reconnect-on-drop (backoff: 1s, 2s, 4s, …, capped at 5 min) → auth-refresh
  on 401 or IMAP `BAD`/`NO` on an authenticated command.
- `watch_revocation` hook: on grant-revocation event from the capability
  system (deferred: substrate exposes nothing yet, stub a channel the service
  layer wakes), proactively drops the connection and marks the account
  `Degraded` until re-authorized.
- Consumes G1 (TCP + TLS) + G2 (HTTP) via typed transport parameters, so
  IMAP sync and Gmail HTTP sync share this supervisor.

**Tests.**
- `outbox_fans_out.rs` — insert 100 rows, assert all subscribers see all
  events.
- `outbox_lease_contention.rs` — two publishers with different generations;
  the stale one's commits fail with `LeaseLost`.
- `supervisor_reconnects.rs` — bring a fake IMAP server down mid-IDLE,
  assert reconnect within 5 s, no event loss.
- `supervisor_auth_refresh.rs` — fake server returns `NO AUTHENTICATIONFAILED`
  once; the token provider is asked for a refresh; the second attempt works.

**Exit.** Both sessions' tests pass; `wasmos-email-sync` is the only crate
holding the outbox (ADR-012 pattern), earmarked for extraction once a second
capability demands it.

---

## Phase E2 — durable local store (~3 sessions)

**Scope.** Resolves R0-06, R0-07, R0-08, R0-12, R0-13. Satisfies F-02, F-06,
S-06 (together with E1), partial A-02.

### E2-S1 — SQLite schema + migrations (~1 session)

**Deliverables.**
- `wasmos-email-store::schema` module.
- 11 tables: `accounts`, `messages`, `message_headers` (not denormalised
  blob; indexed for header-match search), `mailboxes`, `mailbox_membership`,
  `flags`, `attachments`, `drafts`, `submissions`, `blobs` (CAS entries),
  `email_events` (already created by E0.5-G4).
- FTS5 virtual table `messages_fts` (R0-12 gap closure) over subject + body
  text with the ASCII + simple-Unicode tokenizer bundled.
- Hand-rolled migration runner — one `schema_version` meta row (R0-13
  pattern from chronos). V1 = whole current schema; V2 slot reserved.
- Indexes: `messages(account_id, received_at DESC)`, `mailbox_membership
  (mailbox_id, position)`, `attachments(message_id)`, `email_events(ack_at,
  created_at)`.

**Tests.** `tests/schema.rs`: fresh DB creates to V1; V1 DB migrates to V1
as a no-op; rejecting a V2 DB (no down-migration) returns a typed error.

### E2-S2 — content-addressed blob layer (~1 session)

**Deliverables.**
- `BlobStore` trait + `ZeroFsBlobStore` impl against `wasi:filesystem` +
  `wasi:io/streams`.
- Staged-finalize write path:
  - `open_write(hint) -> StagedBlobWriter` — opens a temp file at
    `blobs/_staging/<uuid>.tmp`.
  - Writes are streamed through a `DigestingSink<File>` (reusing the
    `wasmos-email-mime` helper).
  - `finalize(writer) -> FinalizedBlob { digest, len }` — moves the temp
    file to `blobs/<digest[0..2]>/<digest>` atomically, inserts into `blobs`
    table, returns the digest as the handle.
  - On drop without finalize → temp file removed.
- Per-account path prefix enforcement: every `BlobStore` call takes an
  `AccountId`; the staging + final paths are scoped to
  `blobs/<account_id>/…` (R0-08 gap closure).
- Reference-counted GC sweep: `BlobStore::sweep()` walks the `attachments` +
  `drafts.attachments` tables, finds unreferenced blobs, deletes them
  (R0-07 gap closure).

**Tests.**
- `write_then_read.rs` — streaming write of 10 MB, digest matches blake3
  of the written bytes, read-back byte-exact.
- `concurrent_writes_same_digest.rs` — two writers race on the same bytes,
  both finalize successfully, one blob on disk.
- `gc_sweeps_unreferenced.rs` — write + finalize + don't reference; sweep
  removes the file + table row; a referenced blob survives.
- `cross_account_blocked.rs` — Account A's store cannot read Account B's
  blob even by digest (SEC-01 witness).

### E2-S3 — 10 000-message corpus import (E2 money test) (~1 session)

**Scope.** Directive §29.2. Verifies the whole store survives realistic
mail volume.

**Deliverables.**
- `crates/wasmos-email-store/tests/corpus/` — a 10 000-message EML corpus
  (generated deterministically from a seed; subjects / bodies drawn from a
  wordlist; attachments synthetic PDFs 1 KB – 5 MB).
- Importer that:
  - Opens each EML via `MailParserFrontend::parse_streaming`.
  - Routes attachment bytes through the streaming sink to the
    `ZeroFsBlobStore`.
  - Writes message + headers + attachments + membership rows in one
    transaction per message.
- Instrumentation: records p50 / p95 / p99 import latency + peak RSS +
  SQLite DB size + blob dir size.

**Tests.** `tests/corpus_import.rs` (behind `--features corpus`): full import
of 10 000 messages, FTS5 search `"invoice"` returns the right subset, DB
re-open after import recovers all messages, a mid-import crash + restart
leaves no partial blobs (recovery guarantee).

**Exit.** Baseline recorded to `notes/perf-baselines.md`. Directive §29.2
money test green.

---

## Phase E3 — capability family + WIT surface + guest integration (~3 sessions)

**Scope.** Satisfies A-01, A-02, S-01, S-02, S-03, I-01. The ultimate §35
money test lives here.

### E3-S1 — WIT surface completion + grant model (~1 session)

**Deliverables.**
- WIT `attachments`, `mailboxes`, `mutations`, `deletion`, `drafts`,
  `submission`, `synchronization`, `events`, `account-admin`,
  `administration` (directive §7.5) added to `wit/deps/wasmos-email/`.
- Grant model types: `Authority::{Read, Mutate, Purge, Send, Admin}` as
  independent dimensions (ADR-007). A `Grant { account, authority_set,
  mailbox_filter }` is the capability token guests actually hold.
- `wasmos-email-types` adds a `grant` module mirroring the WIT; service
  layer enforces every call against the grant set + filter (SEC-03 / SEC-04
  / SEC-15 witnesses).

**Tests.** `wit-smoke` passes (regenerates bindings); `tests/grant_enforcement.rs`
covers the authority-dimension matrix:
- Read grant without Mutate blocks `move_message`.
- Mutate grant without Purge blocks `delete_permanently`.
- Grant scoped to `INBOX` blocks reads of `Sent`.
- Admin grant can issue sub-grants; non-Admin cannot.

### E3-S2 — host-side service wiring (~1 session)

**Deliverables.**
- `wasmos-email-service` crate (new) — the host-side impl of every WIT
  interface. Depends on `wasmos-email-types`, `-mime`, `-store`, `-sync`,
  plus a `ProviderRegistry` (empty here; populated in E4).
- `EmailService::handle_call(call, grant) -> Result<Response, EmailError>`
  dispatcher per interface.
- Component-model binding generation.
- Audit log hook: every mutation records `{actor, authority, target,
  before_hash, after_hash}` to an `audit_log` table (S-03 witness).

**Tests.**
- `tests/service_denies_cross_account.rs`: Account A's grant cannot read
  Account B's messages, mailboxes, attachments, or event stream (S-01
  witness).
- `tests/service_denies_credentials_leak.rs`: no WIT call returns provider
  credentials or raw bearer tokens; `wasmos-tokens` is unreachable from
  the guest (S-02, EMAIL-I1 witness).
- `tests/audit_log_captures_mutations.rs`: a move + a delete produce
  distinct, signed audit rows.

### E3-S3 — reference guest component + §35 money test (~1 session)

**Scope.** Directive §29.4. One authorized guest component, written in Rust
(polyglot comes at E8), exercises discover + search + retrieve + process
through the real WIT.

**Deliverables.**
- `components/email-indexer/` — a wasm component that exports nothing but
  imports `wasmos-email/messages`, `search`, `events`; subscribes to new-
  message events, parses MIME via a local copy of `wasmos-email-mime`
  (guest-side; same crate compiled to `wasm32-wasip2`), and emits a tiny
  structured index to stdout.
- `E3 money test fixture` — a test harness that:
  - Boots the host with a local-only account populated by the E2 corpus
    importer.
  - Loads the `email-indexer` component.
  - Grants it `Authority::Read` scoped to `INBOX`.
  - Asserts the guest produces the expected index entries.
  - Asserts the guest cannot `move_message`, `delete_permanently`, or read
    any mailbox outside `INBOX` (authority dimensions enforced, SEC-01 /
    SEC-03 witnesses).

**Exit.** I-01 acceptance condition met. §29.4 money test green.

---

## Phase E4 — provider adapters + IMAP sync (~4 sessions)

**Scope.** Satisfies F-01, S-04, I-02. R01, R02 risk retirement starts here.

### E4-S1 — provider contract + canonical adapter engine (~1 session)

**Deliverables.**
- `wasmos-email-provider-trait` crate: `Provider` trait with
  `discover_mailboxes`, `fetch_window(uids)`, `watch_changes()`, `apply_mutation(..)`,
  `submit(..)` methods.
- `wasmos-email-provider-shared` crate: the canonical adapter engine — UID
  windowing, fetch planning, change reconciliation. Provider impls call
  into this (A-04, ADR-003 enforcement).
- `ProviderRegistry` populated with a `LocalProvider` first (for the local-
  only accounts path, F-06).

### E4-S2 — IMAP provider (~2 sessions)

**Session 1 — connection + folder listing + fetch.**
- `wasmos-email-provider-imap` crate wrapping `async-imap` 0.9 over the
  G1 transport.
- `discover_mailboxes` via LIST / LSUB.
- `fetch_window(uids)` via UID FETCH with the envelope + BODY[] parts the
  windowing planner requested.
- UID-validity + mod-seq tracking persisted per-mailbox (R01 mitigation
  via UID-based model).

**Session 2 — IDLE + mutations + crash recovery.**
- `watch_changes()` via IDLE + reconnection through G4's connection
  supervisor.
- `apply_mutation` via STORE (flags) and MOVE (move_message).
- Checkpoint recovery: on restart, the sync layer replays from the last
  committed checkpoint; the IMAP adapter rolls forward from the stored
  `(uidvalidity, modseq)`.
- Fault injection tests: kill the process mid-fetch, mid-apply, mid-commit;
  assert recovery leaves no duplicate messages, no lost mutations
  (S-04 witness, directive SYNC-09/10/11).

### E4-S3 — provider contract suite (~1 session)

**Deliverables.**
- `crates/wasmos-email-provider-contract-suite/` — a parametrised suite that
  runs the same ~40 assertions against any `Provider` impl. Verbs:
  - initial sync of a fixture mailbox
  - incremental sync picks up a new message
  - flag change replicates
  - move replicates
  - UID-validity change triggers full resync
  - idempotent re-fetch produces identical canonical form
- Runs against `LocalProvider` (always), `ImapProvider` against Dovecot
  (when `DOVECOT_PORT` set).
- I-02 acceptance condition met when the suite is green on both.

**Exit.** F-01 acceptance condition met. R02 risk closed (canonical engine
shared across providers by construction).

---

## Phase E5 — local search + event replay (~2 sessions)

**Scope.** Satisfies F-03, F-04, R10.

### E5-S1 — structured + FTS5 search (~1 session)

**Deliverables.**
- Search WIT interface backed by FTS5 for body/subject + structured SQL
  predicates (`from:`, `to:`, `has:attachment`, `after:`, `before:`,
  `in:<mailbox>`) composed into one query.
- Index-state tracking: `search_index_state` table records
  `(mailbox_id, last_indexed_uid, rebuild_requested_at)`. A rebuild
  capability exposed through the admin WIT (R10 mitigation).

**Tests.** 20-vector fixture corpus: each query matches an expected set;
rebuild returns identical set to incremental; concurrent writes don't
corrupt FTS5 (shadow table behaviour).

### E5-S2 — event replay (~1 session)

**Deliverables.**
- `events` WIT interface subscription: a guest provides a cursor; the
  service streams events strictly after that cursor; ack advances the
  cursor.
- Durable cursor storage (`event_subscriptions` table); multiple subscribers
  share the publisher but keep independent cursors.
- Replay from any historical cursor (bounded by the event retention policy,
  default 30 days).

**Tests.** Subscribe-from-genesis replays every event; subscribe-at-cursor
starts after it; ack-then-crash-then-resume continues at the ack'd cursor;
retention sweep removes rows older than policy and refuses replay before
that watermark.

**Exit.** F-03 + F-04 acceptance conditions met.

---

## Phase E6 — drafts + SMTP submission + ambiguous outcomes (~2 sessions)

**Scope.** Satisfies F-05, S-05, SEND-02/11, retires R03.

### E6-S1 — draft lifecycle (~1 session)

**Deliverables.**
- `drafts` WIT interface: `create`, `update`, `attach_blob`, `save`,
  `discard`, `submit`.
- `DraftState` transitions enforced at the service boundary (Editing →
  Submitting → Submitted / Failed; Submitted + Failed are terminal).
- Draft serialisation routes through `MailBuilderFrontend` (SEC-11 header
  injection prevention inherited for free).

### E6-S2 — SMTP submission + outbox durability (~1 session)

**Deliverables.**
- `wasmos-email-provider-smtp` crate using `mail-send` 0.4 over G1
  transport.
- Transactional outbox for outbound: `submit()` writes the draft +
  built MIME blob + `Submission{state: Queued}` row in one transaction
  **before** any network I/O (ADR-006). A separate task dispatches queued
  submissions.
- Outcome categories (ADR-009): `Sent{provider_message_id, delivered_at}`,
  `Rejected{smtp_code, reason}`, `Ambiguous{last_bytes_sent, timeout_at,
  reconnect_result}`. `Ambiguous` is preserved verbatim — the app, not
  the service, decides whether to retry (S-05 witness).
- Duplicate-send prevention (R03): on retry after `Ambiguous`, the outbox
  checks for provider-side evidence (search Sent folder by the generated
  Message-ID) before resending.

**Tests.**
- `submit_sent.rs` — fake SMTP returns 250; state transitions to Sent.
- `submit_rejected.rs` — fake SMTP returns 550; state transitions to
  Failed with the SMTP code preserved.
- `submit_ambiguous.rs` — fake SMTP accepts DATA then disconnects before
  250; state transitions to Ambiguous; retry is blocked until the app
  acknowledges the ambiguity (SEND-11 witness).
- `no_duplicate_send.rs` — ambiguous → retry → service finds Message-ID
  in Sent folder → no second DATA command issued (R03 witness).

**Exit.** F-05 acceptance condition met.

---

## Phase E7 — second provider (Gmail HTTP) + JMAP preview (~3 sessions)

**Scope.** Satisfies A-04 (reuse evidence), retires R12.

### E7-S1 — Gmail HTTP provider (~2 sessions)

**Session 1 — fetch + list + watch.**
- `wasmos-email-provider-gmail` crate using G2's `AuthorizedHttpsClient`.
- Gmail REST API: `users.messages.list`, `users.messages.get` (full +
  raw), `users.history.list` for incremental sync.
- Push via `users.watch` + Pub/Sub topic — deferred as a hook; v0.1 uses
  periodic polling (documented limitation, I-06).
- Attachment download streams through G2's streaming body + the store's
  streaming sink — no in-memory copies of large attachments.

**Session 2 — mutations + submit.**
- `users.messages.modify` for label + star changes.
- `users.messages.send` for outbound (replaces E6's SMTP path for Gmail
  accounts).
- Contract suite from E4-S3 runs against the Gmail adapter, pointed at a
  real Google Workspace test account behind a `GMAIL_TEST_ACCOUNT=...` env
  (skipped in CI without it; documented in README).

### E7-S2 — JMAP skeleton (~1 session)

**Scope.** R0-17 gap resolution — `jmap-client` doesn't work with authorized
HTTP, so we roll our own ~400 LOC JMAP client.

**Deliverables.**
- `wasmos-email-provider-jmap` crate with a minimal JMAP core
  implementation: Session resource + `Email/query` + `Email/get` +
  `Email/changes`.
- One contract-suite pass against a public JMAP test server (Fastmail's
  sandbox if available; otherwise a mock JMAP server fixture in-process).
- Submission + push deferred to v0.2 (documented, I-06).

**Exit.** A-04 witnessed (two live providers share the canonical engine);
I-02 extends (contract suite green on three providers if JMAP server
available, two guaranteed).

---

## Phase E8 — polyglot money test (~2 sessions)

**Scope.** Directive §29.9 + §35. The ultimate architectural acceptance.

**Deliverables.**
- Four guest components, one per supported language, each exporting the
  same function (`run_scenario`) and consuming the email WIT:
  - **Rust** — reference impl (reuses E3-S3).
  - **JS/Mohabi** — via the shim protocol (R0-18 constraint); SDK wraps
    the `__sqlite_call_export`-style host-callback into a typed
    client.
  - **Python/Sapera** — CPython 3.14 component (R0-19 external repo
    pinned to a specific rev in `components/python-email-client/README.md`).
  - **Java/Fiji** — mailbox-preopen line protocol (R0-19 constraint); SDK
    is heavier here.
- Scenario: each component lists mailboxes, searches `"invoice"`, fetches
  one matched message's attachments through the streaming sink, composes
  a reply draft with the attachment echoed back, submits it, and reads
  back its own `SubmissionStateChanged` event.
- All four produce byte-equivalent canonical outputs; any divergence
  surfaces as a `PolyglotDivergence` record.

**Tests.** `tests/polyglot_scenario.rs` runs all four under the test
harness; passes only when all four produce the same canonical output and
none holds provider credentials, raw network authority, or provider-
specific knowledge (verified by introspecting the component import set).

**Exit.** §35 ultimate architectural acceptance met.

---

## Phase E9 — conformance, performance, docs, release (~2 sessions)

**Scope.** Satisfies I-03, I-04, I-05, I-06.

### E9-S1 — conformance ledger + performance baselines (~1 session)

**Deliverables.**
- `conformance/ledger.md` — every directive invariant / witness ID moved
  from `not-started` to a concrete test id + last-run timestamp +
  observed value if numeric.
- `notes/perf-baselines.md` — records from E2-S3 (import latency +
  footprint), E3-S3 (guest call p50/p95), E4-S3 (sync round-trip), E6-S2
  (submit round-trip), E8 (polyglot scenario wall-clock).
- Regression threshold: `conformance/perf-thresholds.toml` — a CI check
  compares current run to baseline + fails on >25% regression (directive
  §23.5).

### E9-S2 — ops docs + release (~1 session)

**Deliverables.**
- `docs/ops/recovery.md` — concrete runbook for every crash + corruption
  scenario the sync layer is designed to recover from (directive §27).
- `docs/ops/capacity.md` — storage sizing per account per message, FTS5
  overhead, event retention trade-offs.
- `docs/limitations.md` — I-06 witness. Everything explicitly deferred:
  - true streaming decode direct from the raw MIME slice (S2.2 known
    limitation)
  - JMAP submission + push
  - Gmail push via Pub/Sub
  - mid-connection revocation hook (R0-10)
  - browser lane for network + object-store (R0-09)
  - search internationalisation (ICU tokenizer)
- `CHANGELOG.md` v0.1 entry.
- Release tag `wasmos-email-0.1.0` across the six crates.

**Exit.** All 22 §34 acceptance conditions marked `met`. Release 0.1
tagged.

---

## Cross-cutting threads

### Dependency flips

- **D3 rustls → `ring` provider** (R0-16). Lands with G1. Diff:
  - `[workspace.dependencies] rustls = { version = "0.23", default-features = false, features = ["ring", "logging", "std", "tls12"] }`
  - drop any `aws-lc-rs` feature on downstream consumers; search with
    `rg 'aws-lc-rs' --type toml`.
  - A cross-cutting change — call it out in the G1 PR description.

- **Workspace blake3 pin**: already added for `wasmos-email-mime`
  (S2.2); reused by E2's `DigestingSink<File>` without further change.

### ADR follow-ups

- **ADR-012** (narrow adapters earmarked for extraction) has four
  pending callers: G1, G2, G4 (outbox), E4-S1 (provider-shared engine).
  Each resolution records its extraction trigger in the ADR's "Status"
  section.
- **ADR-013** (preservation + policy-free) — S3 adds the sanitizer-hook
  shape; the ADR text already permits it, but the "Implementation notes"
  section needs the concrete trait name once S3 lands.
- **ADR-005** (SQLite metadata + blob content) — E2-S1 finalises the
  schema; the ADR records V1 column names + indexes as reference.

### Risk retirement order

Risks close as their phases land. Target end-of-campaign state: every
R01–R15 at `closed-via-<phase>`; every R0-01..R0-20 at either
`closed-via-<phase>` or `deferred-to-v0.2` with a line in
`docs/limitations.md`.

### Session-count rollup

- E1 remaining: 2 sessions (S3 + S4)
- E0.5 adapters: 4 sessions (G1 + G2 + G4-S1 + G4-S2)
- E2 durable store: 3 sessions
- E3 capability + guest: 3 sessions
- E4 IMAP + contract suite: 4 sessions
- E5 search + events: 2 sessions
- E6 drafts + submission: 2 sessions
- E7 Gmail + JMAP: 3 sessions
- E8 polyglot: 2 sessions
- E9 conformance + release: 2 sessions

**Total: ~27 sessions** from this point to v0.1 release.

### Natural branch cuts

Suggested commit + PR cadence:

1. One PR per completed slice (E1-S3, E1-S4 each ship independently so
   the differential harness doesn't block the builder).
2. One PR per adapter crate (G1, G2, G4) — each has an exit test, each
   is independently useful.
3. One PR per epoch for E2–E9. E4, E7, E8 may split further if a session
   runs long.
4. All PRs use Conventional Commits (CLAUDE.md global rule); no Claude /
   Anthropic attribution, no emojis.

### Decision points still ahead

The gate decisions D1–D3 at E0 covered everything blocking E1 + E0.5.
Three more decisions arrive later:

- **D4** — at E4-S2 start: Dovecot vs Mailpit as the primary IMAP
  integration fixture. Current recommendation: Dovecot (full IMAP
  surface, UID-validity + IDLE both real). Mailpit lacks IDLE and
  UID-validity change semantics.
- **D5** — at E5-S1 start: FTS5 tokenizer choice for v0.1. Current
  recommendation: `simple` tokenizer (ASCII + whitespace + punctuation
  stripping) + unicode61 fallback for CJK. ICU tokenizer deferred to
  v0.2 (documented in I-06).
- **D6** — at E8 start: polyglot language order if a language's external
  repo is non-functional at that moment. Current recommendation: Rust →
  JS → Python → Java; skip the Java pass if Fiji is blocked (documented
  in I-06) rather than hold the release.

---

## Mapping to §34 acceptance conditions

| ID   | Condition                                                      | Delivered by |
|------|----------------------------------------------------------------|--------------|
| A-01 | Email is a native WasmOS capability family                     | E3           |
| A-02 | All provider connectivity uses authorized connections          | E3 + E4      |
| A-03 | No SMTP receiving server / MTA introduced                      | CI check (E9) |
| A-04 | Provider adapters share the canonical email domain engine       | E4 + E7      |
| F-01 | Real IMAP account syncs + recovers after restart                | E4           |
| F-02 | Messages + MIME + attachments durably stored                    | E2           |
| F-03 | Local structured + full-text search correct                     | E5           |
| F-04 | Authorized components receive + replay email events             | E5           |
| F-05 | Drafts + SMTP submissions supported                             | E6           |
| F-06 | Local-only accounts + EML import work                           | E2           |
| S-01 | Cross-account + cross-tenant access denied                      | E3 + E5      |
| S-02 | Credentials inaccessible to guests                              | E3           |
| S-03 | Read / Mutate / Purge / Send authority independently enforced   | E3 + E6      |
| S-04 | Checkpoint + crash-recovery invariants pass                     | E4           |
| S-05 | Ambiguous outbound outcomes preserved                           | E6           |
| S-06 | MIME parsing + content streaming resource-bounded               | E1 (done) + E2 |
| I-01 | ≥1 guest component consumes the email WIT                       | E3-S3        |
| I-02 | Provider contract suite operational                             | E4-S3        |
| I-03 | Required conformance + regression witnesses pass                | E9           |
| I-04 | Performance + scaling baselines recorded                        | E9           |
| I-05 | Operational docs + recovery procedures exist                    | E9           |
| I-06 | Deferred features + limitations documented                      | E9           |

**§35 ultimate architectural money test:** delivered by E8 (all four
languages) + E3-S3 (authority enforcement + credential isolation
witnessed on the Rust path, re-witnessed on each polyglot path).
