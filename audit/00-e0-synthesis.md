# E0 Synthesis & Gate Decision

**Campaign:** EMAIL-1 — WasmOS Email Services
**Date:** 2026-11-30
**Audits consolidated:** 01 (authorized connections), 02 (WIT conventions),
03 (persistence), 04 (blob storage), 05 (events/scheduling/streaming),
06 (language bindings), 07 (Rust dep audit)

## 1. Gate verdict

**Pass with conditions.** Per §29.1 the acceptance criterion is:

> Every required substrate capability has an identified existing
> implementation, a justified adaptation, or a documented substrate gap.
> A substrate gap must not be silently bypassed through an email-specific
> implementation.

Every substrate need has been dispositioned (see `../notes/risks.md`
R0-01..R0-20). No gap is being silently bypassed. However, the number and
scope of gaps mean **a user decision is required before E1 begins** —
specifically, how each blocking gap should be resolved. The four options
(a/b/c/d) are defined in the risk register and summarized in §4 below.

## 2. What exists today (recoverable substrate)

| Need | Found in | Fit |
|---|---|---|
| Relational metadata with transactions | `wasmos-sqlite` 5-resource WIT; `SqliteService::open(&SqliteConfig)` host API; isolation levels + drop-rollback invariant | **Strong** |
| Single-file transactional outbox | SQLite tx scope covers message rows + event-journal rows + checkpoint rows in one commit (per audit 03) | **Strong** — satisfies SYNC-I1, §18.3, ADR-006 |
| Capability authorization | `CapabilityAuthority::check_network_{connect,send,recv}` + per-op decision model; grants with constraints already supported | **Strong** |
| WIT conventions | Package layout, resource hierarchy (parent-returns-child nesting), additive-evolution semver, resource lifetime via `borrow<T>` — email's directive shape fits cleanly | **Strong** (minor adaptations in §3) |
| OAuth2 token lifecycle | `wasmos-tokens` ships `RefreshingProvider` + `CredentialStore` | **Partial** (needs wiring to HTTP) |
| Content-addressing primitives | Two in-tree CAS impls (`compose-core/blobs.rs` sha-256, `wasmos-artifact-cache` blake3/sha-256), both staged-finalize already | **Partial** (needs streaming layer) |
| Rust email dep candidates | mail-parser / mail-builder / async-imap / lettre all accept trait-object streams; encoding_rs + rustls already workspace-pinned | **Strong** (clear primary selections) |
| FTS5 engine code | Compiled into `libsqlite3-sys` bundled build | **Partial** (no WIT, no tokenizer, no tests) |
| Byte streaming | `wasi:io@0.2.12` pinned; `stream<u8>` in use by `wasmos:host/http-streaming` | **Strong** |

## 3. Justified adaptations (inside EMAIL-1 scope, no escalation)

These are adaptations the email campaign owns, with no cross-cutting
impact outside `wasmos-email-*`:

1. **MIME framing on top of `mail-parser`** (~250 LOC). mail-parser is
   whole-buffer; email writes a header-prefix prefetch + attachment-stream
   policy that writes directly to object storage and parses headers from
   a bounded prefix.
2. **`async-imap` transport glue** (~300 LOC). async-imap is generic over
   `AsyncRead + AsyncWrite + Unpin`. Email provides a `tokio-rustls` wrap
   around an authorized TCP+TLS stream and hands the result to
   `Client::new`.
3. **`lettre` transport glue** (~200 LOC). Use
   `AsyncSmtpConnection::connect_with_transport` which accepts a
   pre-connected stream.
4. **Roll-own JMAP** (~400 LOC). `jmap-client` commits to `reqwest`
   native connector; incompatible with authorized-HTTP. A direct
   JMAP-over-authorized-HTTP implementation is smaller than the
   adaptation.
5. **FTS5 host-side wiring** (~500 LOC). Email exposes its own search
   WIT; raw FTS5 stays host-side. Ship ASCII + simple-Unicode tokenizer
   for v0.1; ICU tokenizer deferred.
6. **Hand-rolled schema migrations** (same pattern chronos already uses:
   `schema_version` meta table + ordered migration functions).
7. **rustls provider pin.** Workspace-wide force to `ring` provider;
   default `aws-lc-rs` breaks `wasm32-wasip2`.
8. **WIT common types decision.** Audit 02 found no shared
   `wasmos:types`. Email will:
   - Use `wasi:clocks/wall-clock.datetime` for timestamps (single source).
   - Define `retryable: bool` + `retry-after-ms: option<u64>` on the
     email `error` record — no precedent, so email establishes the
     convention and can be extracted later.
   - Use `stream<u8>` for all body/attachment transports.
   - Use `chronos.wit`-style `page-request { cursor, limit } /
     page-info { next-cursor }` for pagination.

All adaptations respect ADR-012: narrow-and-reusable primitives, deliberate
non-generalization until a second consumer exists.

## 4. Blocking substrate gaps (require user decision)

Each gap below cannot be resolved by email alone without either (a)
expanding EMAIL-1 to include substrate work, (b) opening a parallel
substrate track, (c) descoping EMAIL-1 to work around it, or (d) building
an email-owned narrow version per ADR-012. The option choices are **not
necessarily uniform across gaps** — some fit (d) cleanly, some don't.

### Gap G1 — TCP+TLS transport provider for IMAP/SMTP
_Risk R0-01. Blocks E4 (IMAP sync) and E6 (SMTP submission)._

The only shipped transport providers are `iroh` (QUIC) and `wss://`
(WebSocket over TCP+TLS). Both are higher-level than what IMAP (port 993,
993 implicit TLS or 143 STARTTLS) and SMTP submission (587 STARTTLS or
465 implicit TLS) need.

**Recommended:** **(d) email-owned narrow adapter.** Add a
`wasmos-email-transport-tcp` crate that implements
`wasmos_transport_trait::TransportProvider` for `tcp+tls://` origins,
with rustls (`ring` provider) and STARTTLS support. Earmark for
extraction once a second capability needs bare TCP+TLS. Alternative:
option (a) — merge it directly into `wasmos-transport-trait` as a shipped
provider.

### Gap G2 — Host-side `AuthorizedHttpsClient` with OAuth refresh binding
_Risk R0-02. Blocks E4 (Gmail/Graph adapters) and E7 (JMAP over HTTP)._

Gmail API, Microsoft Graph, and JMAP all require HTTPS with OAuth2 bearer
tokens, and tokens must auto-refresh. `wasmos-tokens` has the refresh
machinery; `wasmos:host/http*` has the transport. Nothing wires them.

**Recommended:** **(d) email-owned narrow adapter.** `wasmos-email-http`
crate wraps `wasmos:host/http-streaming` with a `wasmos-tokens`
`RefreshingProvider` header injector and 401-retry-with-refresh. ~400
LOC. Provider-independent; strong candidate for future extraction.

### Gap G3 — Account aggregate (grants + credentials + connections)
_Risk R0-03. Blocks E3 (capability integration)._

Each piece — grants, token store, connection provider — exists
independently. The directive's `EmailAccount` (§5.1) binds them. There is
no shared `Account` concept in wasmos today.

**Recommended:** **(d) email-owned.** The account aggregate lives in
`wasmos-email` and references each underlying piece. Generic
account-aggregate extraction is a §28-style future concern.

### Gap G4 — Durable event bus / transactional outbox
_Risk R0-04, R0-05. Blocks E5 (events)._

No canonical bus. Chronos is a scheduler. Audit is write-only. The
relational-projection subscribe is stubbed. Directive §18 explicitly
calls out "existing event infrastructure" as a substrate assumption that
does not actually exist.

**Recommended:** **(d) email-owned, per ADR-012.** `wasmos-email-sync`
writes events to an `email_events` SQLite table in the same transaction
as the domain change (works per audit 03). Delivery is at-least-once via
a journal poll + consumer-cursor. Events are only visible inside the
email WIT subscribe interface; no public bus exposure at E5. This
perfectly matches ADR-012. When calendars or files arrive, the common
primitive gets extracted.

### Gap G5 — Blob/object-store unification
_Risk R0-06, R0-07, R0-08. Blocks E2 (durable local store)._

Three incompatible abstractions. None covers streaming + CAS +
staged-finalize + tenant scoping + GC.

**Recommended:** **mixed (d + partial a).** Build on **ZeroFS**
(filesystem that already exports `wasi:io/streams` + `wasi:filesystem`)
and layer email's needs on top inside `wasmos-email-store`:
- Content-addressing: reuse `wasmos-artifact-cache`'s blake3 digest
  computation on top of a streaming hasher (new code — the existing CAS
  is whole-buffer).
- Staged-finalize: write to `<zerofs-root>/<account>/staging/<temp>`,
  verify digest, rename to `<zerofs-root>/<account>/blobs/<digest>`.
- Per-tenant isolation: account-scoped directory prefix + authorization
  checked at the email service layer, not the ZeroFS layer.
- GC: refcount-based sweep over `email_blobs` metadata; email owns it.

Broader blob-store unification (collapsing `zerofs:component/object-store`,
`wasmos-artifact-cache`, and `wasmos:blob-store`) is **out of scope** for
EMAIL-1 and should be its own campaign.

### Gap G6 — IMAP IDLE / long-lived connection lifecycle
_Risk R0-10, R0-11. Degrades E4; not fully blocking._

Mid-connection revocation is unimplemented in the capability layer.
Chronos does discrete firings, not long-lived services.

**Recommended:** **(d) email-owned for v0.1.** `wasmos-email-sync`
hosts a long-lived-connection supervisor (reconnect, backoff,
auth-refresh, IDLE wake on new-UID, graceful close on
grant-revocation-event). Email polls the capability layer for its own
grant on IDLE wake; a more efficient revocation watch is a §30.4
candidate for later substrate work.

### Gap G7 — Polyglot external repos
_Risk R0-18, R0-19, R0-20. Affects E8._

Mohabi, Sapera (Python), and Fiji (Java) are external repos. The
polyglot money test requires pinned revisions and their differing
dispatch mechanisms (direct linker / base64 call-export / preopen
mailbox) understood.

**Recommended:** **(d) email-owned test fixtures.** EMAIL-1 doesn't
touch those repos. It generates language SDKs against each dispatch
mechanism and ships the four-language integration test in
`wasmos-email-conformance`. CI pins external-repo revisions.

## 5. Proposed revised ordering (if gate passes)

Original §29 ordering: E0→E1→E2→E3→E4→E5→E6→E7→E8→E9.

The audits suggest a minor **E0.5** insertion to parallelize the
substrate-gap adapter crates with E1 (domain model). This keeps the
critical path short.

```
E0  ───────▶ gate decision (THIS DOCUMENT)
       │
       ├──▶ E0.5a:  wasmos-email-transport-tcp   (G1)   ─┐
       ├──▶ E0.5b:  wasmos-email-http            (G2)   ─┤
       ├──▶ E0.5c:  wasmos-email-sync primitives (G4,G6)─┤──▶ merges by E3
       └──▶ E1:     canonical model + MIME       (§29.2)─┘
                     │
                     ▼
                     E2 ─▶ E3 ─▶ E4 ─▶ E5 ─▶ E6 ─▶ E7 ─▶ E8 ─▶ E9
```

- E1 (domain model + MIME) has **zero** blocking dependencies; it can
  start immediately against §29.2 scope.
- E0.5a/b/c crates can be developed in parallel and merged by the time
  E3 (capability integration) begins.
- Gap G3 (Account aggregate) is natively part of E3 and doesn't need its
  own phase.
- Gap G5 (blob unification) is native to E2.

This ordering keeps the directive's E0→E9 structure intact; E0.5 is a
labelling concession for the three adapter crates created in parallel.

## 6. Per-ADR disposition after audit

| ADR | Status before audits | Status after audits |
|---|---|---|
| ADR-001 | Accepted | Accepted — no evidence against |
| ADR-002 | Proposed | **Accepted with G1/G2 adapters.** Email will route all provider connectivity through authorized-connections; G1 + G2 are the adapter work that makes this possible. |
| ADR-003 | Accepted | Accepted |
| ADR-004 | Accepted | Accepted |
| ADR-005 | Proposed | **Accepted with G5 adaptation.** SQLite confirmed; blob storage on ZeroFS + email-owned staged-finalize + CAS layer. |
| ADR-006 | Proposed | **Accepted.** Audit 03 confirmed single-SQLite-file transactional outbox works. |
| ADR-007 | Accepted | Accepted — existing capability mechanism supports grant-level constraints per audit 01. |
| ADR-008 | Accepted | Accepted |
| ADR-009 | Accepted | Accepted |
| ADR-010 | Accepted | **Accepted with FTS5 wiring.** FTS5 is compiled in but needs email-side exposure. |
| ADR-011 | Proposed | **Accepted with polyglot caveats.** Mohabi/Sapera/Fiji dispatch differs; email ships per-language SDKs that honour each. |
| ADR-012 | Accepted | **Doubly validated** — four of six gap resolutions follow this pattern. |
| ADR-013 | Accepted | Accepted |
| ADR-014 | Accepted | Accepted |

## 7. Decisions required from the user

Before E1 begins, the user is asked to confirm or amend the following
three decisions. Current recommendations in **bold**:

### D1. Gap resolution strategy (per §4 above)

For gaps **G1, G2, G3, G4, G5 (blob layer only), G6, G7**: adopt
**(d) email-owned narrow adapters per ADR-012**, explicitly earmarked
for future extraction.

For gap **G5 (broader blob-store unification)**: treat as **out of scope
for EMAIL-1**; propose a follow-on campaign.

### D2. E0.5 parallelization

Approve the small insertion of E0.5a/b/c adapter crates alongside E1 per
§5 above. This does not change §29 ordering structurally; it labels the
small adapter work.

### D3. Dependency selections

Accept primary selections from audit 07:
- `mail-parser` + `mail-builder` (framed for streaming)
- `async-imap` (with authorized stream)
- `lettre` (`AsyncSmtpConnection::connect_with_transport`)
- Roll-our-own JMAP over authorized HTTP
- `encoding_rs` (already in-tree)
- `rustls` **forced to `ring` provider** workspace-wide
- `proptest` + `cargo-fuzz` (fuzz runs host-native only)
- Defer `roaring` until a driver appears

## 8. Open questions (non-blocking; will be answered during E1+)

- O-1 — Should an explicit opt-in `wasmos:email/extension-gmail` interface
  surface Gmail labels and thread-IDs, or should those be visible only
  through the canonical mailbox/thread model? (Deferred to E4 decision
  point.)
- O-2 — What's the policy on preserving original raw messages when
  Gmail/Graph don't expose them? Currently ADR-013 says "record the
  limitation"; need a concrete representation. (Deferred to E1 canonical
  model finalization.)
- O-3 — Should Vela consume the email WIT directly, or should there be
  a thin "Vela mail convenience" interface? (§20.2 says Vela directly;
  confirm during E3.)
- O-4 — What's the policy on the one-SMTP-submission-per-draft vs
  multiple-submissions-with-different-envelopes case? Rare but real
  (bcc stripping, Resent-* headers). (Deferred to E6.)

## 9. Sign-off

E0 audit material is complete. The gate recommendation is:

> **Pass** — proceed to E1 (canonical model + MIME) and E0.5 (adapter
> crates) in parallel, pending user confirmation of D1–D3 above.

Submit for user review.
