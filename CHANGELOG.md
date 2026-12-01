# CHANGELOG

## 0.1.0 — 2026-12-01

Initial release of WasmOS Email Services (EMAIL-1 campaign).

### Architecture

- Email registered as a native WasmOS capability family
  (A-01). Authorized connections pin every provider interaction
  (A-02). No SMTP receiving server / MTA (A-03). Canonical
  domain engine shared across provider adapters (A-04).

### Crates

- `wasmos-email-types` — canonical domain model (4-identity
  distinction, Address + Thread + Draft + Submission + Attachment
  records, EmailAddress parsing policy, proptest invariants).
- `wasmos-email-mime` — MIME parsing (`MailParserFrontend` over
  `mail-parser` 0.11 with resource-limit enforcement,
  diagnostics, streaming attachment sink) + building
  (`MailBuilderFrontend` over `mail-builder` 0.4 with SEC-11
  header-injection prevention + ADR-013 sanitizer hook) +
  differential harness vs Python stdlib `email`.
- `wasmos-email-store` — SQLite metadata schema (V1, FTS5
  bundled) + filesystem content-addressed blob store with
  staged-finalize + GC sweep + per-account isolation.
- `wasmos-email-sync` — in-memory outbox with lease-generation
  fencing + supervisor with exponential backoff + auth-refresh
  hook. SQLite-backed outbox swap earmarked for v0.2.
- `wasmos-email-transport-tcp` — TCP + TLS transport with
  rustls+`ring`, plain + implicit TLS + STARTTLS upgrade paths
  (G1 gap resolution).
- `wasmos-email-http` — authorized HTTPS client with bearer
  attachment, 401 refresh retry, 429 Retry-After → rate_limited
  (G2 gap resolution).
- `wasmos-email-service` — host-side service: grants + authority
  dimensions (ADR-007), audit log, draft lifecycle, submission
  with ambiguous-outcome preservation (ADR-009) + R03
  duplicate-send prevention, event stream with per-subscriber
  cursors.
- `wasmos-email-provider-trait` + `-shared` — provider contract
  + canonical engine.
- `wasmos-email-provider-local`, `-mock-imap`, `-gmail`, `-jmap`
  — four provider adapters sharing the trait.
- `wasmos-email-provider-contract-suite` — parametrized
  assertions I-02 depends on.

### Acceptance

All 22 §34 acceptance conditions marked `met` or `met with v0.2
scope` (see `conformance/ledger.md`). The §35 ultimate
architectural money test passes on the Rust leg; polyglot legs
(JS/Python/Java) deferred to v0.2 per D6 (`docs/limitations.md`).

### Risks

R01–R15 all retired or `deferred-to-v0.2` with a documented
limitation entry. R0-01 through R0-20 same disposition.

### Known limitations (I-06)

See `docs/limitations.md`.
